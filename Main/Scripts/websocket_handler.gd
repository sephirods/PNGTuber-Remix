# Special credits to vj4 for the massive help!!
class_name WebSocketServer
extends Node

signal port_state

signal message_received(peer_id: int, message: String)
signal client_connected(peer_id: int)
signal client_disconnected(peer_id: int)

@export var handshake_headers := PackedStringArray()
@export var supported_protocols := PackedStringArray()
@export var handshake_timout := 7000
@export var use_tls := false
@export var tls_cert: X509Certificate
@export var tls_key: CryptoKey
@export var refuse_new_connections := false:
	set(refuse):
		if refuse:
			pending_peers.clear()
@export var port : int = 9321
var is_working : bool = false

class PendingPeer:
	var connect_time: int
	var tcp: StreamPeerTCP
	var connection: StreamPeer
	var ws: WebSocketPeer

	func _init(p_tcp: StreamPeerTCP) -> void:
		tcp = p_tcp
		connection = p_tcp
		connect_time = Time.get_ticks_msec()

var tcp_server := TCPServer.new()
var pending_peers: Array[PendingPeer] = []
var peers: Dictionary

func listen(nport: int) -> int:
	# Stop any existing server before starting new one
	if tcp_server.is_listening():
		tcp_server.stop()
		pending_peers.clear()
		peers.clear()
	return tcp_server.listen(nport)

func stop() -> void:
	tcp_server.stop()
	pending_peers.clear()
	peers.clear()
	port_state.emit(false)
	is_working = false

func start_websocket_server():
	# Ensure clean state before starting
	if tcp_server.is_listening():
		stop()
	
	var result = listen(port)
	if result == OK:
		is_working = true
		port_state.emit(true)
		print("Server now listening on port ", port)
	else:
		port_state.emit(false)
		is_working = false
		print("Failed to start server on port ", port, " - Error code: ", result)

func send(peer_id: int, message: String) -> int:
	var type := typeof(message)
	if peer_id <= 0:
		# Send to multiple peers, (zero = broadcast, negative = exclude one).
		for id: int in peers:
			if id == -peer_id:
				continue
			if type == TYPE_STRING:
				peers[id].send_text(message)
			else:
				peers[id].put_packet(message)
		return OK

	assert(peers.has(peer_id))
	var socket: WebSocketPeer = peers[peer_id]
	if type == TYPE_STRING:
		return socket.send_text(message)
	return socket.send(var_to_bytes(message))

func get_message(peer_id: int) -> Variant:
	assert(peers.has(peer_id))
	var socket: WebSocketPeer = peers[peer_id]
	if socket.get_available_packet_count() < 1:
		return null
	var pkt: PackedByteArray = socket.get_packet()
	if socket.was_string_packet():
		return pkt.get_string_from_utf8()
	return bytes_to_var(pkt)

func has_message(peer_id: int) -> bool:
	assert(peers.has(peer_id))
	return peers[peer_id].get_available_packet_count() > 0

func _create_peer() -> WebSocketPeer:
	var ws := WebSocketPeer.new()
	ws.supported_protocols = supported_protocols
	ws.handshake_headers = handshake_headers
	return ws

func poll() -> void:
	if not tcp_server.is_listening():
		return

	while not refuse_new_connections and tcp_server.is_connection_available():
		var conn: StreamPeerTCP = tcp_server.take_connection()
		assert(conn != null)
		pending_peers.append(PendingPeer.new(conn))

	var to_remove := []

	for p in pending_peers:
		if not _connect_pending(p):
			if p.connect_time + handshake_timout < Time.get_ticks_msec():
				# Timeout.
				to_remove.append(p)
			continue  # Still pending.

		to_remove.append(p)

	for r: RefCounted in to_remove:
		pending_peers.erase(r)

	to_remove.clear()

	for id: int in peers:
		var p: WebSocketPeer = peers[id]
		p.poll()

		if p.get_ready_state() != WebSocketPeer.STATE_OPEN:
			client_disconnected.emit(id)
			Global.mcp_activity.emit("peer_change")
			to_remove.append(id)
			continue

		while p.get_available_packet_count():
			message_received.emit(id, get_message(id))

	for r: int in to_remove:
		peers.erase(r)
	to_remove.clear()

func _connect_pending(p: PendingPeer) -> bool:
	if p.ws != null:
		# Poll websocket client if doing handshake.
		p.ws.poll()
		var state := p.ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			var id := randi_range(2, 1 << 30)
			peers[id] = p.ws
			client_connected.emit(id)
			Global.mcp_activity.emit("peer_change")
			return true  # Success.
		elif state != WebSocketPeer.STATE_CONNECTING:
			return true  # Failure.
		return false  # Still connecting.
	elif p.tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return true  # TCP disconnected.
	elif not use_tls:
		# TCP is ready, create WS peer.
		p.ws = _create_peer()
		p.ws.accept_stream(p.tcp)
		return false  # WebSocketPeer connection is pending.

	else:
		if p.connection == p.tcp:
			assert(tls_key != null and tls_cert != null)
			var tls := StreamPeerTLS.new()
			tls.accept_stream(p.tcp, TLSOptions.server(tls_key, tls_cert))
			p.connection = tls
		p.connection.poll()
		var status: StreamPeerTLS.Status = p.connection.get_status()
		if status == StreamPeerTLS.STATUS_CONNECTED:
			p.ws = _create_peer()
			p.ws.accept_stream(p.connection)
			return false  # WebSocketPeer connection is pending.
		if status != StreamPeerTLS.STATUS_HANDSHAKING:
			return true  # Failure.

		return false

func _process(_delta: float) -> void:
	poll()
	
func _ready() -> void:
	message_received.connect(_on_message)
	var resolved_port := port
	var env_port := OS.get_environment("PNGTUBER_WS_PORT")
	if env_port.is_valid_int():
		resolved_port = int(env_port)
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--ws-port="):
			var p := arg.trim_prefix("--ws-port=")
			if p.is_valid_int():
				resolved_port = int(p)
	port = resolved_port
	call_deferred("_auto_start_studio_ws")

func _auto_start_studio_ws() -> void:
	Settings.theme_settings.websocket_id = port
	if not is_working:
		start_websocket_server()

func find_sprite_by_identifier(identifier: String):
	"""Find a sprite object by its name or ID"""
	# First try to find by name
	for sprite in get_tree().get_nodes_in_group("Sprites"):
		if sprite.sprite_name == identifier:
			return sprite
	
	# If not found by name, try to find by ID (handle both int and float)
	if identifier.is_valid_int() or identifier.is_valid_float():
		var sprite_id = int(identifier.to_float())
		for sprite in get_tree().get_nodes_in_group("Sprites"):
			if sprite.sprite_id == sprite_id:
				return sprite
	
	return null

func hide_sprite_by_identifier(identifier: String) -> bool:
	"""Hide a sprite by its name or ID. If it's a group, hides all children too. Returns true if successful, false if sprite not found"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		# Hide the main sprite
		sprite.sprite_data.visible = false
		sprite.visible = false
		sprite.save_state(Global.current_state)
		if sprite.has_node("%Sprite2D"):
			sprite.get_node("%Sprite2D").visible = false
		if "was_active_before" in sprite:
			sprite.was_active_before = false
		
		# Hide all children recursively if this is a group
		var children = get_all_sprite_children_recursive(sprite)
		for child in children:
			child.sprite_data.visible = false
			child.visible = false
			child.save_state(Global.current_state)
			if child.has_node("%Sprite2D"):
				child.get_node("%Sprite2D").visible = false
			if "was_active_before" in child:
				child.was_active_before = false
		
		Global.reinfo.emit()
		Global.update_layer_visib.emit()
		return true
	return false

func show_sprite_by_identifier(identifier: String) -> bool:
	"""Show a sprite by its name or ID. If it's a group, shows all children too. Returns true if successful, false if sprite not found"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		# Show the main sprite
		sprite.sprite_data.visible = true
		sprite.visible = true
		sprite.save_state(Global.current_state)
		if sprite.has_node("%Sprite2D"):
			sprite.get_node("%Sprite2D").visible = true
		if "was_active_before" in sprite:
			sprite.was_active_before = true
		
		# Show all children recursively if this is a group
		var children = get_all_sprite_children_recursive(sprite)
		for child in children:
			child.sprite_data.visible = true
			child.visible = true
			child.save_state(Global.current_state)
			if child.has_node("%Sprite2D"):
				child.get_node("%Sprite2D").visible = true
			if "was_active_before" in child:
				child.was_active_before = true
		
		Global.reinfo.emit()
		Global.update_layer_visib.emit()
		return true
	return false

func toggle_sprite_by_identifier(identifier: String) -> Dictionary:
	"""Toggle a sprite's visibility by its name or ID. If it's a group, toggles all children too. Returns result dictionary with success status and visibility state"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		var current_visibility = sprite.get_value("visible")
		var new_visibility = !current_visibility
		
		# Toggle the main sprite
		sprite.sprite_data.visible = new_visibility
		sprite.visible = new_visibility
		sprite.save_state(Global.current_state)
		
		# Sync with reaction_config logic
		if sprite.has_node("%Sprite2D"):
			sprite.get_node("%Sprite2D").visible = new_visibility
		if "was_active_before" in sprite:
			sprite.was_active_before = new_visibility
		
		# Toggle all children recursively if this is a group
		var children = get_all_sprite_children_recursive(sprite)
		for child in children:
			child.sprite_data.visible = new_visibility
			child.visible = new_visibility
			child.save_state(Global.current_state)
			if child.has_node("%Sprite2D"):
				child.get_node("%Sprite2D").visible = new_visibility
			if "was_active_before" in child:
				child.was_active_before = new_visibility
		
		Global.reinfo.emit()
		Global.update_layer_visib.emit()
		return {"success": true, "visible": new_visibility}
	return {"success": false}

func get_sprite_children(parent_sprite) -> Array:
	"""Get all direct children of a sprite"""
	var children = []
	for sprite in get_tree().get_nodes_in_group("Sprites"):
		if sprite.parent_id == parent_sprite.sprite_id:
			children.append(sprite)
	return children

func get_all_sprite_children_recursive(parent_sprite) -> Array:
	"""Get all children of a sprite recursively (including grandchildren, etc.)"""
	var all_children = []
	var direct_children = get_sprite_children(parent_sprite)
	
	for child in direct_children:
		all_children.append(child)
		# Recursively get grandchildren
		all_children.append_array(get_all_sprite_children_recursive(child))
	
	return all_children

func has_children(sprite) -> bool:
	"""Check if a sprite has any children"""
	return get_sprite_children(sprite).size() > 0

func get_all_groups() -> Array:
	"""Get a list of all sprites that have children (groups)"""
	var groups = []
	for sprite in get_tree().get_nodes_in_group("Sprites"):
		if has_children(sprite):
			var children = get_sprite_children(sprite)
			var child_names = []
			for child in children:
				child_names.append(child.sprite_name)
			
			groups.append({
				"name": sprite.sprite_name,
				"visible": sprite.get_value("visible"),
				"id": sprite.sprite_id,
				"children": child_names,
				"child_count": children.size()
			})
	return groups

func get_all_sprite_names() -> Array:
	"""Get a list of all sprite names with their current visibility status and group info"""
	var sprite_list = []
	for sprite in get_tree().get_nodes_in_group("Sprites"):
		var children = get_sprite_children(sprite)
		var child_names = []
		for child in children:
			child_names.append(child.sprite_name)
		
		sprite_list.append({
			"name": sprite.sprite_name,
			"visible": sprite.get_value("visible"),
			"id": sprite.sprite_id,
			"is_group": has_children(sprite),
			"children": child_names,
			"parent_id": sprite.parent_id
		})
	return sprite_list

func find_state_by_name_or_id(identifier: String) -> int:
	"""Find a state by its name or ID. Returns the state index or -1 if not found"""
	var state_buttons = get_tree().get_nodes_in_group("StateButtons")
	
	# First try to find by name
	for i in range(state_buttons.size()):
		var state_button = state_buttons[i]
		if state_button.state_name == identifier:
			return i
	
	# If not found by name, try to find by ID (1-based indexing)
	if identifier.is_valid_int() or identifier.is_valid_float():
		var state_id = int(identifier.to_float()) - 1  # Convert to 0-based index
		if state_id >= 0 and state_id < state_buttons.size():
			return state_id
	
	return -1

func get_all_state_names() -> Array:
	"""Get a list of all state names with their IDs"""
	var state_list = []
	var state_buttons = get_tree().get_nodes_in_group("StateButtons")
	for i in range(state_buttons.size()):
		var state_button = state_buttons[i]
		state_list.append({
			"name": state_button.state_name,
			"id": i + 1,  # 1-based for user friendliness
			"is_current": i == Global.current_state
		})
	return state_list

func load_model_by_path(model_path: String) -> bool:
	"""Load a model by its file path. Returns true if successful, false if failed"""
	if not FileAccess.file_exists(model_path):
		return false
	
	if not (model_path.ends_with(".pngRemix") or model_path.ends_with(".save")):
		return false
	
	# Use SaveAndLoad directly to load the model
	SaveAndLoad.load_file(model_path)
	return true

func move_sprite_by_identifier(identifier: String, target_position: Vector2, duration: float, reset: bool = false, reset_delay: float = 0.0) -> bool:
	"""Move a sprite to a specific position with animation"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		var original_position = sprite.position
		var tween = create_tween()
		tween.tween_property(sprite, "position", target_position, duration)
		
		if reset:
			# Wait for reset_delay, then return to original position
			tween.tween_interval(reset_delay)
			tween.tween_property(sprite, "position", original_position, duration)
		
		tween.tween_callback(func(): sprite.save_state(Global.current_state))
		return true
	return false

func animate_sprite_by_identifier(identifier: String, target_scale: Vector2, target_rotation: float, duration: float, reset: bool = false, reset_delay: float = 0.0) -> bool:
	"""Animate sprite scale and rotation"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		var original_scale = sprite.scale
		var original_rotation = sprite.rotation
		var tween = create_tween()
		tween.parallel().tween_property(sprite, "scale", target_scale, duration)
		tween.parallel().tween_property(sprite, "rotation", deg_to_rad(target_rotation), duration)
		
		if reset:
			# Wait for reset_delay, then return to original state
			tween.tween_interval(reset_delay)
			tween.parallel().tween_property(sprite, "scale", original_scale, duration)
			tween.parallel().tween_property(sprite, "rotation", original_rotation, duration)
		
		tween.tween_callback(func(): sprite.save_state(Global.current_state))
		return true
	return false

func shake_sprite_by_identifier(identifier: String, intensity: float, duration: float) -> bool:
	"""Shake a sprite with random movement"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		var original_position = sprite.position
		var tween = create_tween()
		
		# Create shake effect with multiple random positions
		var shake_steps = int(duration * 20)  # 20 shakes per second
		for i in range(shake_steps):
			var random_offset = Vector2(
				randf_range(-intensity, intensity),
				randf_range(-intensity, intensity)
			)
			tween.tween_property(sprite, "position", original_position + random_offset, duration / shake_steps)
		
		# Return to original position
		tween.tween_property(sprite, "position", original_position, 0.1)
		tween.tween_callback(func(): sprite.save_state(Global.current_state))
		return true
	return false

func bounce_sprite_by_identifier(identifier: String, height: float, duration: float) -> bool:
	"""Bounce a sprite up and down"""
	var sprite = find_sprite_by_identifier(identifier)
	if sprite != null:
		var original_position = sprite.position
		var bounce_position = original_position + Vector2(0, -height)
		
		var tween = create_tween()
		# Bounce up
		tween.tween_property(sprite, "position", bounce_position, duration / 2)
		tween.tween_property(sprite, "position", bounce_position + Vector2(0, height * 0.1), duration / 8)
		# Bounce down
		tween.tween_property(sprite, "position", original_position, duration / 2)
		tween.tween_callback(func(): sprite.save_state(Global.current_state))
		return true
	return false

func _resolve_label_for_mcp(identifier: String) -> String:
	var trimmed := identifier.strip_edges()
	if trimmed.is_empty():
		return ""
	var spr = find_sprite_by_identifier(trimmed)
	if spr != null and is_instance_valid(spr):
		return str(spr.sprite_name)
	return trimmed


func _truncate_mcp_label(txt: String, max_len: int = 34) -> String:
	if txt.length() <= max_len:
		return txt
	return txt.substr(0, max_len - 3) + "..."


func _describe_mcp_event(evt_name: String, json_data: Dictionary) -> String:
	var raw_ident := str(json_data.get(
		"sprite_name",
		json_data.get(
			"sprite_id",
			json_data.get("id", json_data.get("group_name", json_data.get("group_id", "")))
		)
	))
	var target := _resolve_label_for_mcp(raw_ident)
	var text := evt_name
	match evt_name:
		"ping":
			text = "Handshake"
		"list_sprites":
			text = "Reading sprites"
		"list_states":
			text = "Reading states"
		"list_groups":
			text = "Reading groups"
		"state":
			var s_ident := str(json_data.get("state_name", json_data.get("state_id", "")))
			text = "State → %s" % s_ident
		"create_folder":
			text = "New folder: %s" % str(json_data.get("sprite_name", "Folder"))
		"import_sprite":
			var imp_name := str(json_data.get("sprite_name", json_data.get("file_path", "").get_file()))
			text = "Importing: %s" % imp_name
		"replace_sprite_image":
			text = "Replacing image: %s" % target
		"reparent_sprite":
			text = "Moving: %s" % target
		"rename_sprite":
			var new_n := str(json_data.get("new_name", "")).strip_edges()
			text = "Renaming: %s → %s" % [target, new_n]
		"delete_sprite":
			text = "Deleting: %s" % target
		"get_sprite_info":
			text = "Inspecting: %s" % target
		"set_sprite_properties":
			text = "Editing: %s" % target
		"hide_sprite", "hide_group":
			text = "Hiding: %s" % target
		"show_sprite", "show_group":
			text = "Showing: %s" % target
		"toggle_sprite", "toggle_group":
			text = "Toggling: %s" % target
		"move_sprite", "animate_sprite", "shake_sprite", "bounce_sprite":
			text = "Animating: %s" % target
		"add_state":
			text = "Adding state: %s" % str(json_data.get("state_name", ""))
		"rename_state":
			text = "Renaming state: %s" % str(json_data.get("new_name", json_data.get("state_name", "")))
		"delete_state":
			text = "Deleting state: %s" % str(json_data.get("state_name", json_data.get("state_id", "")))
		"set_state_hotkey":
			text = "Hotkey: %s" % str(json_data.get("state_name", json_data.get("state_id", "")))
		"get_model_settings":
			text = "Reading settings"
		"set_model_settings":
			text = "Updating settings"
		"set_ui_mode":
			text = "Switching UI mode"
		"simulate_input":
			text = "Simulating input"
		"capture_screenshot":
			text = "Taking screenshot"
		"save_model":
			text = "Saving model"
		"load_model":
			text = "Loading model"
		"new_project":
			text = "New project"
		_:
			text = evt_name.replace("_", " ").capitalize()
	return _truncate_mcp_label(text, 34)


func _on_message(peer_id: int, message: String):
	print("Received message from peer %d: %s" % [peer_id, message])
	var json_data:Dictionary = {}
	var json = JSON.new()
	var error = json.parse(message)
	if error != OK:
		print("Error parsing message as JSON: %s" % message)
		send(peer_id, JSON.stringify({"event": "error", "message": "Invalid JSON format", "error_line": json.get_error_line(), "error_message": json.get_error_message()}))
		return
	
	json_data = json.data
	
	# Validate that json_data is a dictionary
	if typeof(json_data) != TYPE_DICTIONARY:
		print("Invalid message format: expected dictionary, got %s" % typeof(json_data))
		send(peer_id, JSON.stringify({"event": "error", "message": "Invalid message format: expected JSON object"}))
		return
	
	print(json_data)
	if json_data.has("event"):
			var evt_name := str(json_data["event"])
			Global.mcp_activity.emit(_describe_mcp_event(evt_name, json_data))
			if Global.mcp_paused and evt_name != "ping":
				send(peer_id, JSON.stringify({"event": evt_name, "result": "failed", "error": "MCP paused by user"}))
				return
			match evt_name:
				"ping":
					#print("Received ping from peer %d" % peer_id)
					send(peer_id, JSON.stringify({"event": "pong"}))
				"state":
					#print("Change state received from peer %d " % peer_id)
					#print(json_data["state_id"])
					
					# Support both state_name and state_id parameters
					var identifier = str(json_data.get("state_name", json_data.get("state_id", "")))
					var state_index = find_state_by_name_or_id(identifier)
					
					if state_index >= 0:
						var state_buttons = get_tree().get_nodes_in_group("StateButtons")
						var state_button = state_buttons[state_index]
						state_button.select_state()
						Global.get_sprite_states(state_index)
						send(peer_id, JSON.stringify({"event": "state", "result": "success", "state_id": state_index + 1, "state_name": state_button.state_name}))
					else:
						send(peer_id, JSON.stringify({"event": "state", "result": "failed", "error": "state not found", "identifier": identifier, "available_states": Global.settings_dict.get("states").size()}))
				"general":
					var key = str(json_data["key"])
					var actions_found = trigger_sprites_by_physical_key(key)
					send(peer_id, JSON.stringify({"event": "general", "result": "success", "key": key, "actions_found": actions_found}))
				"hide_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var result = hide_sprite_by_identifier(identifier)
					if result:
						send(peer_id, JSON.stringify({"event": "hide_sprite", "result": "success", "identifier": identifier}))
					else:
						send(peer_id, JSON.stringify({"event": "hide_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"show_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var result = show_sprite_by_identifier(identifier)
					if result:
						send(peer_id, JSON.stringify({"event": "show_sprite", "result": "success", "identifier": identifier}))
					else:
						send(peer_id, JSON.stringify({"event": "show_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"toggle_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var reverse = json_data.get("reverse", false)
					var match_sprite = json_data.get("match_sprite", "")
					
					var result
					if match_sprite != "":
						var target = find_sprite_by_identifier(identifier)
						var source = find_sprite_by_identifier(match_sprite)
						if target != null and source != null:
							var source_visible = source.get_value("visible")
							var new_visible = !source_visible if reverse else source_visible
							target.sprite_data.visible = new_visible
							target.visible = new_visible
							target.save_state(Global.current_state)
							if target.has_node("%Sprite2D"):
								target.get_node("%Sprite2D").visible = new_visible
							if "was_active_before" in target:
								target.was_active_before = new_visible
							
							Global.reinfo.emit()
							Global.update_layer_visib.emit()
							result = {"success": true, "visible": new_visible}
						else:
							result = {"success": false}
					else:
						result = toggle_sprite_by_identifier(identifier)
						if reverse and result.has("success"):
							# If reverse was requested but no match_sprite, we just toggle again? 
							# No, reverse without match doesn't make much sense for a single toggle.
							# But we'll keep it simple: if match_sprite is provided, we sync.
							pass

					if result.has("success"):
						var visibility_state = "visible" if result.visible else "hidden"
						send(peer_id, JSON.stringify({"event": "toggle_sprite", "result": "success", "identifier": identifier, "visibility": visibility_state}))
					else:
						send(peer_id, JSON.stringify({"event": "toggle_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"list_sprites":
					var sprite_list = get_all_sprite_names()
					send(peer_id, JSON.stringify({"event": "list_sprites", "result": "success", "sprites": sprite_list}))
				"list_states":
					print("Debug: list_states command received")
					var state_buttons = get_tree().get_nodes_in_group("StateButtons")
					print("Debug: Found ", state_buttons.size(), " state buttons")
					
					if state_buttons.size() == 0:
						send(peer_id, JSON.stringify({"event": "list_states", "result": "failed", "error": "no state buttons found"}))
					else:
						var state_list = get_all_state_names()
						print("Debug: State list: ", state_list)
						send(peer_id, JSON.stringify({"event": "list_states", "result": "success", "states": state_list}))
				"load_model":
					var file_path = json_data.get("file_path", "")
					if file_path == "":
						send(peer_id, JSON.stringify({"event": "load_model", "result": "failed", "error": "file_path is required"}))
					else:
						var result = load_model_by_path(file_path)
						if result:
							send(peer_id, JSON.stringify({"event": "load_model", "result": "success", "file_path": file_path}))
						else:
							send(peer_id, JSON.stringify({"event": "load_model", "result": "failed", "file_path": file_path, "error": "failed to load model"}))
				"list_groups":
					var groups = get_all_groups()
					send(peer_id, JSON.stringify({"event": "list_groups", "result": "success", "groups": groups}))
				"hide_group":
					var identifier = str(json_data.get("group_name", json_data.get("group_id", json_data.get("id", ""))))
					var result = hide_sprite_by_identifier(identifier)
					if result:
						send(peer_id, JSON.stringify({"event": "hide_group", "result": "success", "identifier": identifier}))
					else:
						send(peer_id, JSON.stringify({"event": "hide_group", "result": "failed", "identifier": identifier, "error": "group not found"}))
				"show_group":
					var identifier = str(json_data.get("group_name", json_data.get("group_id", json_data.get("id", ""))))
					var result = show_sprite_by_identifier(identifier)
					if result:
						send(peer_id, JSON.stringify({"event": "show_group", "result": "success", "identifier": identifier}))
					else:
						send(peer_id, JSON.stringify({"event": "show_group", "result": "failed", "identifier": identifier, "error": "group not found"}))
				"toggle_group":
					var identifier = str(json_data.get("group_name", json_data.get("group_id", json_data.get("id", ""))))
					var reverse = json_data.get("reverse", false)
					var match_sprite = json_data.get("match_sprite", "")
					
					var result
					if match_sprite != "":
						var target = find_sprite_by_identifier(identifier)
						var source = find_sprite_by_identifier(match_sprite)
						if target != null and source != null:
							var source_visible = source.get_value("visible")
							var new_visible = !source_visible if reverse else source_visible
							
							# Apply to group (and children)
							target.sprite_data.visible = new_visible
							target.visible = new_visible
							target.save_state(Global.current_state)
							if target.has_node("%Sprite2D"):
								target.get_node("%Sprite2D").visible = new_visible
							if "was_active_before" in target:
								target.was_active_before = new_visible
								
							var children = get_all_sprite_children_recursive(target)
							for child in children:
								child.sprite_data.visible = new_visible
								child.visible = new_visible
								child.save_state(Global.current_state)
								if child.has_node("%Sprite2D"):
									child.get_node("%Sprite2D").visible = new_visible
								if "was_active_before" in child:
									child.was_active_before = new_visible
							
							Global.reinfo.emit()
							Global.update_layer_visib.emit()
							result = {"success": true, "visible": new_visible}
						else:
							result = {"success": false}
					else:
						result = toggle_sprite_by_identifier(identifier)

					if result.has("success"):
						var visibility_state = "visible" if result.visible else "hidden"
						send(peer_id, JSON.stringify({"event": "toggle_group", "result": "success", "identifier": identifier, "visibility": visibility_state}))
					else:
						send(peer_id, JSON.stringify({"event": "toggle_group", "result": "failed", "identifier": identifier, "error": "group not found"}))
				"move_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var x = json_data.get("x", 0.0)
					var y = json_data.get("y", 0.0)
					var duration = json_data.get("duration", 1.0)
					var reset = json_data.get("reset", false)
					var reset_delay = json_data.get("reset_delay", 0.0)
					var result = move_sprite_by_identifier(identifier, Vector2(x, y), duration, reset, reset_delay)
					if result:
						send(peer_id, JSON.stringify({"event": "move_sprite", "result": "success", "identifier": identifier, "x": x, "y": y, "duration": duration, "reset": reset}))
					else:
						send(peer_id, JSON.stringify({"event": "move_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"animate_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var scale_x = json_data.get("scale_x", json_data.get("scale", 1.0))
					var scale_y = json_data.get("scale_y", scale_x)
					var rotation = json_data.get("rotation", 0.0)
					var duration = json_data.get("duration", 1.0)
					var reset = json_data.get("reset", false)
					var reset_delay = json_data.get("reset_delay", 0.0)
					var result = animate_sprite_by_identifier(identifier, Vector2(scale_x, scale_y), rotation, duration, reset, reset_delay)
					if result:
						send(peer_id, JSON.stringify({"event": "animate_sprite", "result": "success", "identifier": identifier, "scale_x": scale_x, "scale_y": scale_y, "rotation": rotation, "duration": duration, "reset": reset}))
					else:
						send(peer_id, JSON.stringify({"event": "animate_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"shake_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var intensity = json_data.get("intensity", 10.0)
					var duration = json_data.get("duration", 1.0)
					var result = shake_sprite_by_identifier(identifier, intensity, duration)
					if result:
						send(peer_id, JSON.stringify({"event": "shake_sprite", "result": "success", "identifier": identifier, "intensity": intensity, "duration": duration}))
					else:
						send(peer_id, JSON.stringify({"event": "shake_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"bounce_sprite":
					var identifier = str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))
					var height = json_data.get("height", 20.0)
					var duration = json_data.get("duration", 0.5)
					var result = bounce_sprite_by_identifier(identifier, height, duration)
					if result:
						send(peer_id, JSON.stringify({"event": "bounce_sprite", "result": "success", "identifier": identifier, "height": height, "duration": duration}))
					else:
						send(peer_id, JSON.stringify({"event": "bounce_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}))
				"throw_item":
					if Global.throwable_spawner == null or not is_instance_valid(Global.throwable_spawner):
						send(peer_id, JSON.stringify({"event": "throw_item", "result": "failed", "error": "throwable spawner not active"}))
					else:
						var item_name = str(json_data.get("item_name", ""))
						var amount = int(json_data.get("amount", 1))
						var variance = float(json_data.get("variance", -1.0))
						var both_sides_val = -1
						if json_data.has("both_sides"):
							both_sides_val = 1 if bool(json_data["both_sides"]) else 0
						
						var found_img = null
						if item_name != "":
							for img in Global.image_manager_data:
								if img.image_name == item_name:
									found_img = img
									break
						
						if found_img != null:
							Global.throwable_spawner.throw_specific_item(found_img, amount, variance, both_sides_val)
							send(peer_id, JSON.stringify({"event": "throw_item", "result": "success", "item_name": item_name, "amount": amount}))
						else:
							send(peer_id, JSON.stringify({"event": "throw_item", "result": "failed", "item_name": item_name, "error": "item not found"}))
				"throw_random":
					if Global.throwable_spawner == null or not is_instance_valid(Global.throwable_spawner):
						send(peer_id, JSON.stringify({"event": "throw_random", "result": "failed", "error": "throwable spawner not active"}))
					else:
						var amount = int(json_data.get("amount", -1))
						var variance = float(json_data.get("variance", -1.0))
						var both_sides_val = -1
						if json_data.has("both_sides"):
							both_sides_val = 1 if bool(json_data["both_sides"]) else 0
							
						if amount > 0:
							Global.throwable_spawner.throw_random_items(amount, variance, both_sides_val)
						else:
							Global.throwable_spawner.throw_random_items(Global.throwable_spawner.throw_per_trigger, variance, both_sides_val)
						
						send(peer_id, JSON.stringify({"event": "throw_random", "result": "success"}))
				"toggle_throwables_pause":
					if Global.throwable_spawner == null or not is_instance_valid(Global.throwable_spawner):
						send(peer_id, JSON.stringify({"event": "toggle_throwables_pause", "result": "failed", "error": "throwable spawner not active"}))
					else:
						var new_state = !Global.throwable_spawner.is_paused
						if json_data.has("pause"):
							new_state = bool(json_data["pause"])
						Global.throwable_spawner.set_paused(new_state)
						send(peer_id, JSON.stringify({"event": "toggle_throwables_pause", "result": "success", "is_paused": new_state}))
				"new_project":
					var res = await _handle_new_project()
					send(peer_id, JSON.stringify(res))
				"save_model":
					var save_path = str(json_data.get("file_path", ""))
					var res = await _handle_save_model(save_path)
					send(peer_id, JSON.stringify(res))
				"import_sprite":
					var res = await _handle_import_sprite(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"create_folder":
					var res = await _handle_create_folder(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"replace_sprite_image":
					var res = _handle_replace_sprite_image(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"reparent_sprite":
					var res = await _handle_reparent_sprite(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"rename_sprite":
					var res = _handle_rename_sprite(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"delete_sprite":
					var res = _handle_delete_sprite(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"get_sprite_info":
					var res = _handle_get_sprite_info(json_data)
					send(peer_id, JSON.stringify(res))
				"set_sprite_properties":
					var res = _handle_set_sprite_properties(json_data)
					send(peer_id, JSON.stringify(res))
				"add_state":
					var res = _handle_add_state(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"rename_state":
					var res = _handle_rename_state(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"delete_state":
					var res = _handle_delete_state(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"set_state_hotkey":
					var res = _handle_set_state_hotkey(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"get_model_settings":
					var res = _handle_get_model_settings()
					send(peer_id, JSON.stringify(res))
				"set_model_settings":
					var res = _handle_set_model_settings(json_data)
					if res.get("result") == "success": Global.mark_dirty()
					send(peer_id, JSON.stringify(res))
				"set_ui_mode":
					var res = _handle_set_ui_mode(json_data)
					send(peer_id, JSON.stringify(res))
				"simulate_input":
					var res = _handle_simulate_input(json_data)
					send(peer_id, JSON.stringify(res))
				"capture_screenshot":
					var res = await _handle_capture_screenshot(json_data)
					send(peer_id, JSON.stringify(res))
				_:
					send(peer_id, JSON.stringify({"event": "error", "message": "Unknown event: " + str(json_data.get("event", "unknown"))}))
					#print(Global.current_state)
	else:
		# No "event" key found in the message
		send(peer_id, JSON.stringify({"event": "error", "message": "Missing 'event' field in message"}))

func trigger_sprites_by_physical_key(key_str: String) -> Array:
	var key_code = OS.find_keycode_from_string(key_str)
	if key_code == KEY_NONE:
		# Manual fallback for common number keys if string search fails
		match key_str:
			"0": key_code = KEY_0
			"1": key_code = KEY_1
			"2": key_code = KEY_2
			"3": key_code = KEY_3
			"4": key_code = KEY_4
			"5": key_code = KEY_5
			"6": key_code = KEY_6
			"7": key_code = KEY_7
			"8": key_code = KEY_8
			"9": key_code = KEY_9

	if key_code == KEY_NONE:
		return []

	var items_triggered = []
	for sprite in get_tree().get_nodes_in_group("Sprites"):
		var triggered = false
		
		# 1. Check if this is the sprite's main Bind Key
		if sprite.get("saved_event") is InputEventKey:
			if sprite.saved_event.keycode == key_code or sprite.saved_event.physical_keycode == key_code:
				toggle_sprite_by_identifier(str(sprite.sprite_id))
				items_triggered.append(sprite.sprite_name + " (Toggle)")
				triggered = true
		
		# 2. Check if this is one of the sprite's Hide Keys
		if !triggered:
			var action_name = str(sprite.sprite_id) + "Disappear"
			if InputMap.has_action(action_name):
				for event in InputMap.action_get_events(action_name):
					if event is InputEventKey:
						if event.keycode == key_code or event.physical_keycode == key_code:
							hide_sprite_by_identifier(str(sprite.sprite_id))
							items_triggered.append(sprite.sprite_name + " (Hide)")
							break
							
	return items_triggered

# ============================================================================
# Studio Authoring, Rigging, State, Simulation & Screenshot Extensions
# ============================================================================

func _extract_sprite_identifier(json_data: Dictionary) -> String:
	return str(json_data.get("sprite_name", json_data.get("sprite_id", json_data.get("id", ""))))

func _to_vec2(val: Variant, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if val is Vector2:
		return val
	if val is Vector2i:
		return Vector2(val.x, val.y)
	if val is Array and val.size() >= 2:
		return Vector2(float(val[0]), float(val[1]))
	if val is Dictionary and val.has("x") and val.has("y"):
		return Vector2(float(val["x"]), float(val["y"]))
	return fallback

func _to_color(val: Variant, fallback: Color = Color.WHITE) -> Color:
	if val is Color:
		return val
	if val is String:
		return Color.from_string(val, fallback)
	if val is Array and val.size() >= 3:
		var a: float = float(val[3]) if val.size() >= 4 else 1.0
		return Color(float(val[0]), float(val[1]), float(val[2]), a)
	if val is Dictionary and val.has("r") and val.has("g") and val.has("b"):
		return Color(float(val["r"]), float(val["g"]), float(val["b"]), float(val.get("a", 1.0)))
	return fallback

func _json_safe(val: Variant) -> Variant:
	if val == null or val is bool or val is int or val is float or val is String:
		return val
	if val is Vector2:
		return [val.x, val.y]
	if val is Vector2i:
		return [val.x, val.y]
	if val is Color:
		return "#" + val.to_html(true)
	if val is Array:
		var arr := []
		for item in val:
			arr.append(_json_safe(item))
		return arr
	if val is Dictionary:
		var out := {}
		for k in val.keys():
			out[str(k)] = _json_safe(val[k])
		return out
	return str(val)

func _key_to_input_event(key_str: String) -> InputEventKey:
	var trimmed := key_str.strip_edges()
	if trimmed.is_empty():
		return null
	var kc := OS.find_keycode_from_string(trimmed)
	if kc == KEY_NONE:
		match trimmed:
			"0": kc = KEY_0
			"1": kc = KEY_1
			"2": kc = KEY_2
			"3": kc = KEY_3
			"4": kc = KEY_4
			"5": kc = KEY_5
			"6": kc = KEY_6
			"7": kc = KEY_7
			"8": kc = KEY_8
			"9": kc = KEY_9
	if kc == KEY_NONE:
		return null
	var ev := InputEventKey.new()
	ev.keycode = kc
	ev.physical_keycode = kc
	return ev

func _find_states_ui() -> Node:
	if Global.main != null and is_instance_valid(Global.main):
		var found: Node = Global.main.find_child("StatesStuff", true, false)
		if found != null:
			return found
	return get_tree().root.find_child("StatesStuff", true, false)

func _ensure_sprite_states_synced(sprite) -> void:
	var state_count := get_tree().get_nodes_in_group("StateButtons").size()
	if state_count <= 0:
		state_count = 1
	while sprite.states.size() < state_count:
		sprite.states.append(sprite.sprite_data.duplicate(true))

func _load_image_data_from_file(file_path: String, spawn, do_trim: bool, do_offset: bool) -> ImageData:
	var image_data := ImageData.new()
	var ext := file_path.get_extension().to_lower()
	if ext == "gif":
		ImageTextureLoaderManager.import_gif(file_path, image_data)
	else:
		var apng_test = AImgIOAPNGImporter.load_from_file(file_path)
		if apng_test != ["No frames", null]:
			ImageTextureLoaderManager.import_apng_sprite(file_path, image_data)
		else:
			var img := Image.load_from_file(file_path)
			if img == null or img.is_empty():
				return null
			var prev_trim := ImageTextureLoaderManager.trim
			var prev_offset := ImageTextureLoaderManager.should_offset
			ImageTextureLoaderManager.trim = do_trim
			ImageTextureLoaderManager.should_offset = do_offset
			ImageTextureLoaderManager.import_png(img, spawn, image_data, do_trim, do_offset)
			ImageTextureLoaderManager.trim = prev_trim
			ImageTextureLoaderManager.should_offset = prev_offset
			image_data.image_data = FileAccess.get_file_as_bytes(file_path)
			if not do_trim:
				image_data.cached_png_bytes = image_data.image_data
			image_data.image_name = file_path.get_file().get_basename()
	Global.image_manager_data.append(image_data)
	Global.remake_image_manager.emit()
	return image_data

func _is_descendant(candidate, potential_ancestor) -> bool:
	var cur = candidate
	var guard := 0
	while cur != null and is_instance_valid(cur) and guard < 128:
		if cur == potential_ancestor:
			return true
		if cur.parent_id == 0:
			break
		cur = find_sprite_by_identifier(str(cur.parent_id))
		guard += 1
	return false

func _apply_parenting(sprite, parent_ident: String, keep_global: bool = false) -> Dictionary:
	var og_global: Vector2 = sprite.global_position
	if parent_ident == "" or parent_ident == "0" or parent_ident.to_lower() == "root":
		if sprite.get_parent() != null:
			sprite.get_parent().remove_child(sprite)
		Global.sprite_container.add_child(sprite)
		sprite.parent_id = 0
	else:
		var parent_sprite = find_sprite_by_identifier(parent_ident)
		if parent_sprite == null:
			return {"ok": false, "error": "parent sprite not found: " + parent_ident}
		if parent_sprite == sprite or _is_descendant(parent_sprite, sprite):
			return {"ok": false, "error": "cannot parent sprite to itself or its descendant"}
		if not parent_sprite.has_node("%Sprite2D"):
			return {"ok": false, "error": "parent has no %Sprite2D container"}
		if sprite.get_parent() != null:
			sprite.get_parent().remove_child(sprite)
		parent_sprite.get_node("%Sprite2D").add_child(sprite)
		sprite.parent_id = parent_sprite.sprite_id

	if keep_global:
		sprite.global_position = og_global
		sprite.sprite_data.position = sprite.position
	sprite.save_state(Global.current_state)
	return {"ok": true, "parent_id": sprite.parent_id}

func _handle_new_project() -> Dictionary:
	if Global.main == null or not is_instance_valid(Global.main):
		return {"event": "new_project", "result": "failed", "error": "Global.main is not ready"}
	Global.simulated_mouth = "auto"
	Global.simulated_blink = "auto"
	Global.image_manager_data.clear()
	Global.remake_image_manager.emit()
	Global.save_path = ""
	Global.new_file.emit()
	Global.main.clear_sprites()
	Global.settings_dict.max_fps = 60
	Global.settings_dict.should_delta = true
	if Global.top_ui != null and Global.top_ui.has_method("update_fps"):
		Global.top_ui.update_fps(60)
	Global.project_updates.emit("New Project!")
	await get_tree().process_frame
	await get_tree().process_frame
	Global.current_state = 0
	var btns := get_tree().get_nodes_in_group("StateButtons")
	if btns.size() > 0:
		btns[0].select_state()
	Global.load_sprite_states(0)
	Global.remake_layers.emit()
	return {"event": "new_project", "result": "success", "states": get_all_state_names()}

func _handle_save_model(file_path: String) -> Dictionary:
	if file_path.strip_edges().is_empty():
		return {"event": "save_model", "result": "failed", "error": "file_path is required"}
	if not file_path.ends_with(".pngRemix"):
		file_path += ".pngRemix"
	var base_dir := file_path.get_base_dir()
	if not base_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(base_dir)
	for sprt in get_tree().get_nodes_in_group("Sprites"):
		if sprt != null and is_instance_valid(sprt):
			sprt.save_state(Global.current_state)
	if Global.sprite_container != null and Global.sprite_container.has_method("save_state"):
		Global.sprite_container.save_state(Global.current_state)
	await SaveAndLoad.save_model(file_path)
	if not FileAccess.file_exists(file_path):
		return {"event": "save_model", "result": "failed", "file_path": file_path, "error": "file was not created"}
	var f := FileAccess.open(file_path, FileAccess.READ)
	var sz := f.get_length() if f != null else 0
	if f != null:
		f.close()
	return {"event": "save_model", "result": "success", "file_path": file_path, "size_bytes": sz}

func _handle_import_sprite(json_data: Dictionary) -> Dictionary:
	var file_path := str(json_data.get("file_path", ""))
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return {"event": "import_sprite", "result": "failed", "error": "file not found: " + file_path}
	var sprite_type := str(json_data.get("sprite_type", "Sprite2D"))
	if sprite_type != "Sprite2D" and sprite_type != "WiggleApp":
		return {"event": "import_sprite", "result": "failed", "error": "unsupported sprite_type: " + sprite_type}

	UndoRedoManager.push_scene_snapshot()
	var sprte_obj
	if sprite_type == "WiggleApp":
		sprte_obj = ImageTextureLoaderManager.appendage_scene.instantiate()
	else:
		sprte_obj = ImageTextureLoaderManager.sprite_scene.instantiate()

	var do_trim := bool(json_data.get("trim", false))
	var do_offset := bool(json_data.get("offset_on_trim", true))
	var image_data := _load_image_data_from_file(file_path, sprte_obj, do_trim, do_offset)
	if image_data == null:
		sprte_obj.queue_free()
		return {"event": "import_sprite", "result": "failed", "error": "failed to load image: " + file_path}

	var img_tex := CanvasTexture.new()
	img_tex.diffuse_texture = image_data.runtime_texture
	sprte_obj.get_node("%Sprite2D").texture = img_tex

	var custom_name := str(json_data.get("sprite_name", "")).strip_edges()
	sprte_obj.sprite_name = custom_name if not custom_name.is_empty() else image_data.image_name
	sprte_obj.referenced_data = image_data
	sprte_obj.used_image_id = image_data.id
	sprte_obj.sprite_id = float(sprte_obj.get_instance_id())
	sprte_obj.disappear_keys = str(sprte_obj.sprite_id) + "Disappear"
	if not InputMap.has_action(str(sprte_obj.sprite_id)):
		InputMap.add_action(str(sprte_obj.sprite_id))
	if not InputMap.has_action(sprte_obj.disappear_keys):
		InputMap.add_action(sprte_obj.disappear_keys)

	Global.sprite_container.add_child(sprte_obj)
	if sprte_obj.has_node("%Grab"):
		sprte_obj.get_node("%Grab").anchors_preset = Control.LayoutPreset.PRESET_FULL_RECT

	if json_data.has("parent"):
		var parent_ident := str(json_data.get("parent", ""))
		if not parent_ident.is_empty():
			var p_res := _apply_parenting(sprte_obj, parent_ident, false)
			if not p_res.get("ok", false):
				sprte_obj.queue_free()
				return {"event": "import_sprite", "result": "failed", "error": p_res.get("error", "parenting failed")}

	if json_data.has("position"):
		var pos := _to_vec2(json_data["position"], sprte_obj.sprite_data.position)
		sprte_obj.sprite_data.position = pos
		sprte_obj.position = pos
	if json_data.has("offset"):
		var off := _to_vec2(json_data["offset"], sprte_obj.sprite_data.offset)
		sprte_obj.sprite_data.offset = off
		sprte_obj.get_node("%Sprite2D").position = off
	if json_data.has("scale"):
		var sc := _to_vec2(json_data["scale"], sprte_obj.sprite_data.scale)
		sprte_obj.sprite_data.scale = sc
		sprte_obj.scale = sc
	if json_data.has("rotation"):
		sprte_obj.sprite_data.rotation = float(json_data["rotation"])
		sprte_obj.rotation = float(json_data["rotation"])
	if json_data.has("z_index"):
		sprte_obj.sprite_data.z_index = int(json_data["z_index"])
	if json_data.has("visible"):
		var vis := bool(json_data["visible"])
		sprte_obj.sprite_data.visible = vis
		sprte_obj.visible = vis
		sprte_obj.was_active_before = vis if sprte_obj.is_asset else true
		if sprte_obj.has_node("%Sprite2D"):
			sprte_obj.get_node("%Sprite2D").visible = vis if sprte_obj.is_asset else true

	if sprite_type == "WiggleApp":
		sprte_obj.correct_sprite_size()
		sprte_obj.update_wiggle_parts()

	sprte_obj.states = []
	_ensure_sprite_states_synced(sprte_obj)
	sprte_obj.save_state(Global.current_state)
	sprte_obj.get_state(Global.current_state)

	Global.update_layers.emit(0, sprte_obj, sprite_type)
	await get_tree().process_frame
	Global.remake_layers.emit()

	return {
		"event": "import_sprite",
		"result": "success",
		"sprite_name": sprte_obj.sprite_name,
		"sprite_id": sprte_obj.sprite_id,
		"parent_id": sprte_obj.parent_id,
		"sprite_type": sprite_type,
		"image_id": sprte_obj.used_image_id,
	}

func _handle_create_folder(json_data: Dictionary) -> Dictionary:
	UndoRedoManager.push_scene_snapshot()
	var sprte_obj = ImageTextureLoaderManager.sprite_scene.instantiate()
	Global.sprite_container.add_child(sprte_obj)
	var canv := CanvasTexture.new()
	canv.diffuse_texture = Global.folder_texture
	sprte_obj.get_node("%Sprite2D").texture = canv
	sprte_obj.sprite_name = str(json_data.get("sprite_name", "Folder"))
	sprte_obj.sprite_data.folder = true
	sprte_obj.sprite_id = float(sprte_obj.get_instance_id())
	sprte_obj.disappear_keys = str(sprte_obj.sprite_id) + "Disappear"
	if not InputMap.has_action(str(sprte_obj.sprite_id)):
		InputMap.add_action(str(sprte_obj.sprite_id))
	if not InputMap.has_action(sprte_obj.disappear_keys):
		InputMap.add_action(sprte_obj.disappear_keys)

	if json_data.has("parent"):
		var parent_ident := str(json_data.get("parent", ""))
		if not parent_ident.is_empty():
			var p_res := _apply_parenting(sprte_obj, parent_ident, false)
			if not p_res.get("ok", false):
				sprte_obj.queue_free()
				return {"event": "create_folder", "result": "failed", "error": p_res.get("error", "parenting failed")}

	if json_data.has("position"):
		var pos := _to_vec2(json_data["position"], Vector2.ZERO)
		sprte_obj.sprite_data.position = pos
		sprte_obj.position = pos
	if json_data.has("z_index"):
		sprte_obj.sprite_data.z_index = int(json_data["z_index"])
	if json_data.has("visible"):
		var vis := bool(json_data["visible"])
		sprte_obj.sprite_data.visible = vis
		sprte_obj.visible = vis
		sprte_obj.was_active_before = vis if sprte_obj.is_asset else true
		if sprte_obj.has_node("%Sprite2D"):
			sprte_obj.get_node("%Sprite2D").visible = vis if sprte_obj.is_asset else true

	sprte_obj.states = []
	_ensure_sprite_states_synced(sprte_obj)
	sprte_obj.save_state(Global.current_state)
	sprte_obj.get_state(Global.current_state)
	Global.update_layers.emit(0, sprte_obj, "Sprite2D")
	await get_tree().process_frame
	Global.remake_layers.emit()

	return {
		"event": "create_folder",
		"result": "success",
		"sprite_name": sprte_obj.sprite_name,
		"sprite_id": sprte_obj.sprite_id,
		"parent_id": sprte_obj.parent_id,
	}

func _handle_replace_sprite_image(json_data: Dictionary) -> Dictionary:
	var identifier := _extract_sprite_identifier(json_data)
	var file_path := str(json_data.get("file_path", ""))
	var sprite = find_sprite_by_identifier(identifier)
	if sprite == null:
		return {"event": "replace_sprite_image", "result": "failed", "identifier": identifier, "error": "sprite not found"}
	if sprite.get_value("folder"):
		return {"event": "replace_sprite_image", "result": "failed", "identifier": identifier, "error": "cannot replace image on a folder"}
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return {"event": "replace_sprite_image", "result": "failed", "identifier": identifier, "error": "file not found: " + file_path}

	var do_trim := bool(json_data.get("trim", false))
	var do_offset := bool(json_data.get("offset_on_trim", true))
	UndoRedoManager.push_scene_snapshot()
	var image_data := _load_image_data_from_file(file_path, sprite, do_trim, do_offset)
	if image_data == null:
		return {"event": "replace_sprite_image", "result": "failed", "identifier": identifier, "error": "failed to load image"}

	var img_can := CanvasTexture.new()
	img_can.diffuse_texture = ImageTextureLoaderManager.check_flips(image_data.runtime_texture, sprite)
	if sprite.used_image_id_normal != 0 and sprite.referenced_data_normal != null:
		img_can.normal_texture = ImageTextureLoaderManager.check_flips(sprite.referenced_data_normal.runtime_texture, sprite)
	sprite.get_node("%Sprite2D").texture = img_can
	sprite.used_image_id = image_data.id
	sprite.referenced_data = image_data
	if sprite.sprite_type == "WiggleApp":
		sprite.correct_sprite_size()
		sprite.update_wiggle_parts()
	sprite.save_state(Global.current_state)
	if sprite.treeitem != null:
		ImageTrimmer.set_thumbnail(sprite.treeitem)
	Global.reinfo.emit()
	return {"event": "replace_sprite_image", "result": "success", "identifier": identifier, "image_id": image_data.id}

func _handle_reparent_sprite(json_data: Dictionary) -> Dictionary:
	var identifier := _extract_sprite_identifier(json_data)
	var sprite = find_sprite_by_identifier(identifier)
	if sprite == null:
		return {"event": "reparent_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}
	var parent_ident := str(json_data.get("parent", json_data.get("parent_name", json_data.get("parent_id", ""))))
	var keep_global := bool(json_data.get("keep_global_position", false))
	UndoRedoManager.push_scene_snapshot()
	var res := _apply_parenting(sprite, parent_ident, keep_global)
	if not res.get("ok", false):
		return {"event": "reparent_sprite", "result": "failed", "identifier": identifier, "error": res.get("error", "failed")}
	await get_tree().process_frame
	Global.remake_layers.emit()
	return {"event": "reparent_sprite", "result": "success", "identifier": identifier, "parent_id": res["parent_id"]}

func _handle_rename_sprite(json_data: Dictionary) -> Dictionary:
	var identifier := _extract_sprite_identifier(json_data)
	var new_name := str(json_data.get("new_name", "")).strip_edges()
	var sprite = find_sprite_by_identifier(identifier)
	if sprite == null:
		return {"event": "rename_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}
	if new_name.is_empty():
		return {"event": "rename_sprite", "result": "failed", "identifier": identifier, "error": "new_name is required"}
	UndoRedoManager.push_scene_snapshot()
	sprite.sprite_name = new_name
	Global.remake_layers.emit()
	Global.reinfo.emit()
	return {"event": "rename_sprite", "result": "success", "sprite_id": sprite.sprite_id, "sprite_name": sprite.sprite_name}

func _handle_delete_sprite(json_data: Dictionary) -> Dictionary:
	var identifier := _extract_sprite_identifier(json_data)
	var sprite = find_sprite_by_identifier(identifier)
	if sprite == null:
		return {"event": "delete_sprite", "result": "failed", "identifier": identifier, "error": "sprite not found"}
	UndoRedoManager.push_scene_snapshot()
	var delete_children := bool(json_data.get("delete_children", true))
	var to_delete: Array = []
	if delete_children:
		to_delete = get_all_sprite_children_recursive(sprite)
	else:
		for child in get_sprite_children(sprite):
			_apply_parenting(child, "", true)
	to_delete.append(sprite)
	for s in to_delete:
		if s != null and is_instance_valid(s):
			if InputMap.has_action(s.disappear_keys):
				InputMap.erase_action(s.disappear_keys)
			if InputMap.has_action(str(s.sprite_id)):
				InputMap.erase_action(str(s.sprite_id))
			if s in Global.held_sprites:
				Global.held_sprites.erase(s)
			if s.treeitem != null and is_instance_valid(s.treeitem):
				s.treeitem.free()
			s.free()
	Global.deselect.emit()
	Global.remake_layers.emit()
	return {"event": "delete_sprite", "result": "success", "deleted_count": to_delete.size()}

func _handle_get_sprite_info(json_data: Dictionary) -> Dictionary:
	var identifier := _extract_sprite_identifier(json_data)
	var sprite = find_sprite_by_identifier(identifier)
	if sprite == null:
		return {"event": "get_sprite_info", "result": "failed", "identifier": identifier, "error": "sprite not found"}
	var children := []
	for c in get_sprite_children(sprite):
		children.append({"sprite_name": c.sprite_name, "sprite_id": c.sprite_id})
	return {
		"event": "get_sprite_info",
		"result": "success",
		"sprite_name": sprite.sprite_name,
		"sprite_id": sprite.sprite_id,
		"parent_id": sprite.parent_id,
		"sprite_type": sprite.sprite_type,
		"used_image_id": sprite.used_image_id,
		"is_asset": sprite.is_asset,
		"was_active_before": sprite.was_active_before,
		"should_disappear": sprite.should_disappear,
		"show_only": sprite.show_only,
		"hold_to_show": sprite.hold_to_show,
		"flipped_h": sprite.flipped_h,
		"flipped_v": sprite.flipped_v,
		"rotated": sprite.rotated,
		"children": children,
		"state_count": sprite.states.size(),
		"sprite_data": _json_safe(sprite.sprite_data),
	}

func _coerce_sprite_prop(key: String, raw_val: Variant, sprite) -> Variant:
	var ref: Variant = null
	if sprite.cached_defaults.has(key):
		ref = sprite.cached_defaults[key]
	elif sprite.sprite_data.has(key):
		ref = sprite.sprite_data[key]
	if ref is Vector2:
		return _to_vec2(raw_val, ref)
	if ref is Color:
		return _to_color(raw_val, ref)
	if ref is bool:
		return bool(raw_val)
	if ref is int:
		return int(raw_val)
	if ref is float:
		return float(raw_val)
	return raw_val

func _handle_set_sprite_properties(json_data: Dictionary) -> Dictionary:
	var identifier := _extract_sprite_identifier(json_data)
	var sprite = find_sprite_by_identifier(identifier)
	if sprite == null:
		return {"event": "set_sprite_properties", "result": "failed", "identifier": identifier, "error": "sprite not found"}
	var props = json_data.get("properties", {})
	if typeof(props) != TYPE_DICTIONARY:
		return {"event": "set_sprite_properties", "result": "failed", "error": "properties must be an object"}

	_ensure_sprite_states_synced(sprite)
	var all_states := bool(json_data.get("all_states", false))
	var target_state := Global.current_state
	if json_data.has("state_id") and json_data["state_id"] != null:
		target_state = int(json_data["state_id"]) - 1
		if target_state < 0 or target_state >= sprite.states.size():
			return {"event": "set_sprite_properties", "result": "failed", "error": "invalid state_id"}

	var target_indices: Array[int] = []
	if all_states:
		for i in range(sprite.states.size()):
			target_indices.append(i)
	else:
		target_indices.append(target_state)

	# Node-level properties (shared across states)
	if props.has("is_asset"):
		sprite.is_asset = bool(props["is_asset"])
	if props.has("should_disappear"):
		sprite.should_disappear = bool(props["should_disappear"])
	if props.has("show_only"):
		sprite.show_only = bool(props["show_only"])
	if props.has("hold_to_show"):
		sprite.hold_to_show = bool(props["hold_to_show"])
	if props.has("was_active_before"):
		sprite.was_active_before = bool(props["was_active_before"])
	if props.has("layer_color"):
		sprite.layer_color = _to_color(props["layer_color"], sprite.layer_color)
	if props.has("hotkey"):
		var hk := str(props["hotkey"])
		var ev := _key_to_input_event(hk)
		sprite.saved_event = ev
		if not InputMap.has_action(str(sprite.sprite_id)):
			InputMap.add_action(str(sprite.sprite_id))
		InputMap.action_erase_events(str(sprite.sprite_id))
		if ev != null:
			InputMap.action_add_event(str(sprite.sprite_id), ev)
	if props.has("hide_keys"):
		var hkeys = props["hide_keys"]
		if not InputMap.has_action(sprite.disappear_keys):
			InputMap.add_action(sprite.disappear_keys)
		InputMap.action_erase_events(sprite.disappear_keys)
		if hkeys is Array:
			for k in hkeys:
				var hev := _key_to_input_event(str(k))
				if hev != null:
					InputMap.action_add_event(sprite.disappear_keys, hev)

	const NODE_LEVEL_KEYS := ["is_asset", "should_disappear", "show_only", "hold_to_show", "was_active_before", "layer_color", "hotkey", "hide_keys"]

	var undo_entries: Array = []
	for st_idx in target_indices:
		var state_dict: Dictionary = sprite.states[st_idx]
		if state_dict.is_empty():
			state_dict = sprite.sprite_data.duplicate(true)
		else:
			var merged: Dictionary = sprite.sprite_data.duplicate(true)
			merged.merge(state_dict, true)
			state_dict = merged

		for k in props.keys():
			var key_str := str(k)
			if key_str in NODE_LEVEL_KEYS:
				continue
			var prev_val = state_dict.get(key_str, sprite.cached_defaults.get(key_str))
			var coerced_val = _coerce_sprite_prop(key_str, props[k], sprite)
			if prev_val != null and prev_val != coerced_val:
				undo_entries.append({
					"node": sprite,
					"sprite_id": sprite.sprite_id,
					"action": key_str,
					"value": prev_val,
					"new_val": coerced_val,
					"state": st_idx,
				})
			state_dict[key_str] = coerced_val
		sprite.states[st_idx] = state_dict

	if not undo_entries.is_empty():
		UndoRedoManager.push_data(undo_entries)
	else:
		Global.mark_dirty()

	if all_states or target_state == Global.current_state:
		sprite.get_state(Global.current_state)
		if props.has("visible"):
			var vis := bool(props["visible"])
			sprite.visible = vis
			if sprite.is_asset:
				sprite.was_active_before = vis
				if sprite.has_node("%Sprite2D"):
					sprite.get_node("%Sprite2D").visible = vis
			else:
				sprite.was_active_before = true
				if sprite.has_node("%Sprite2D"):
					sprite.get_node("%Sprite2D").visible = true
		if sprite.has_node("%ReactionConfig"):
			sprite.get_node("%ReactionConfig").update_to_mode_change(Global.mode)

	Global.reinfo.emit()
	Global.update_layer_visib.emit()
	return {"event": "set_sprite_properties", "result": "success", "identifier": sprite.sprite_name, "updated_states": target_indices.size()}

func _handle_add_state(json_data: Dictionary) -> Dictionary:
	var states_ui := _find_states_ui()
	if states_ui == null:
		return {"event": "add_state", "result": "failed", "error": "StatesStuff UI node not found"}
	for sprt in get_tree().get_nodes_in_group("Sprites"):
		sprt.save_state(Global.current_state)

	var dup_current := bool(json_data.get("duplicate_current", true))
	if dup_current:
		states_ui._on_duplicate_state_pressed()
	else:
		states_ui.add_state()

	var btns := get_tree().get_nodes_in_group("StateButtons")
	var new_idx := btns.size() - 1
	var new_btn = btns[new_idx]
	var desired_name := str(json_data.get("state_name", "")).strip_edges()
	if not desired_name.is_empty():
		new_btn.state_name = desired_name
		new_btn.text = desired_name

	if json_data.has("hotkey"):
		var ev := _key_to_input_event(str(json_data["hotkey"]))
		new_btn.saved_event = ev
		new_btn.update_stuff()

	if bool(json_data.get("select", true)):
		Global.current_state = new_idx
		new_btn.select_state()
		Global.load_sprite_states(new_idx)

	return {
		"event": "add_state",
		"result": "success",
		"state_id": new_idx + 1,
		"state_name": new_btn.state_name,
	}

func _handle_rename_state(json_data: Dictionary) -> Dictionary:
	var identifier := str(json_data.get("state_name", json_data.get("state_id", "")))
	var new_name := str(json_data.get("new_name", "")).strip_edges()
	var idx := find_state_by_name_or_id(identifier)
	if idx < 0:
		return {"event": "rename_state", "result": "failed", "error": "state not found"}
	if new_name.is_empty():
		return {"event": "rename_state", "result": "failed", "error": "new_name is required"}
	var btns := get_tree().get_nodes_in_group("StateButtons")
	btns[idx].state_name = new_name
	btns[idx].text = new_name
	return {"event": "rename_state", "result": "success", "state_id": idx + 1, "state_name": new_name}

func _handle_delete_state(json_data: Dictionary) -> Dictionary:
	var states_ui := _find_states_ui()
	if states_ui == null:
		return {"event": "delete_state", "result": "failed", "error": "StatesStuff UI node not found"}
	var identifier := str(json_data.get("state_name", json_data.get("state_id", "")))
	var idx := find_state_by_name_or_id(identifier)
	if idx < 0:
		return {"event": "delete_state", "result": "failed", "error": "state not found"}
	if Global.settings_dict.states.size() <= 1:
		return {"event": "delete_state", "result": "failed", "error": "cannot delete the last remaining state"}
	Global.current_state = idx
	states_ui._on_delete_state_pressed()
	return {"event": "delete_state", "result": "success", "states": get_all_state_names()}

func _handle_set_state_hotkey(json_data: Dictionary) -> Dictionary:
	var identifier := str(json_data.get("state_name", json_data.get("state_id", "")))
	var hotkey := str(json_data.get("hotkey", ""))
	var idx := find_state_by_name_or_id(identifier)
	if idx < 0:
		return {"event": "set_state_hotkey", "result": "failed", "error": "state not found"}
	var btns := get_tree().get_nodes_in_group("StateButtons")
	var btn = btns[idx]
	var ev := _key_to_input_event(hotkey)
	btn.saved_event = ev
	if not InputMap.has_action(btn.input_key):
		InputMap.add_action(btn.input_key)
	InputMap.action_erase_events(btn.input_key)
	if ev != null:
		InputMap.action_add_event(btn.input_key, ev)
	return {"event": "set_state_hotkey", "result": "success", "state_id": idx + 1, "state_name": btn.state_name, "hotkey": hotkey}

func _handle_get_model_settings() -> Dictionary:
	var container_anim := {}
	if Global.sprite_container != null:
		container_anim = {
			"mouth_closed": Global.sprite_container.mouth_closed,
			"mouth_open": Global.sprite_container.mouth_open,
			"current_mc_anim": Global.sprite_container.current_mc_anim,
			"current_mo_anim": Global.sprite_container.current_mo_anim,
			"should_squish": Global.sprite_container.should_squish,
			"squish_amount": Global.sprite_container.squish_amount,
			"bounce_state": Global.sprite_container.bounce_state,
			"state_param_mc": _json_safe(Global.sprite_container.state_param_mc),
			"state_param_mo": _json_safe(Global.sprite_container.state_param_mo),
		}
	return {
		"event": "get_model_settings",
		"result": "success",
		"ui_mode": Global.mode,
		"current_state": Global.current_state + 1,
		"settings": _json_safe(Global.settings_dict),
		"model_animation": container_anim,
	}

func _handle_set_model_settings(json_data: Dictionary) -> Dictionary:
	var settings = json_data.get("settings", {})
	if typeof(settings) == TYPE_DICTIONARY:
		for k in settings.keys():
			var key_str := str(k)
			if key_str == "states" or key_str == "light_states" or key_str == "saved_inputs" or key_str == "cycles":
				continue
			if Global.settings_dict.has(key_str):
				var cur = Global.settings_dict[key_str]
				if cur is Vector2:
					Global.settings_dict[key_str] = _to_vec2(settings[k], cur)
				elif cur is Color:
					Global.settings_dict[key_str] = _to_color(settings[k], cur)
				elif cur is bool:
					Global.settings_dict[key_str] = bool(settings[k])
				elif cur is int:
					Global.settings_dict[key_str] = int(settings[k])
				elif cur is float:
					Global.settings_dict[key_str] = float(settings[k])
				else:
					Global.settings_dict[key_str] = settings[k]

		if settings.has("zoom") and Global.camera != null:
			Global.camera.zoom = Global.settings_dict.zoom
		if settings.has("pan") and Global.camera_pos != null:
			Global.camera_pos.global_position = Global.settings_dict.pan
		if Global.mode == 1:
			RenderingServer.set_default_clear_color(Global.settings_dict.bg_color)
			get_viewport().transparent_bg = Global.settings_dict.is_transparent

	var anim = json_data.get("model_animation", null)
	if typeof(anim) == TYPE_DICTIONARY and Global.sprite_container != null:
		var sc = Global.sprite_container
		for ak in ["mouth_closed", "mouth_open", "current_mc_anim", "current_mo_anim", "should_squish", "squish_amount", "bounce_state"]:
			if anim.has(ak):
				sc.set(ak, anim[ak])
		if anim.has("state_param_mc") and typeof(anim["state_param_mc"]) == TYPE_DICTIONARY:
			sc.state_param_mc.merge(anim["state_param_mc"], true)
		if anim.has("state_param_mo") and typeof(anim["state_param_mo"]) == TYPE_DICTIONARY:
			sc.state_param_mo.merge(anim["state_param_mo"], true)
		if anim.has("dim_color"):
			sc.dim_color = _to_color(anim["dim_color"], sc.dim_color)
		sc.save_state(Global.current_state)

	return {"event": "set_model_settings", "result": "success"}

func _handle_set_ui_mode(json_data: Dictionary) -> Dictionary:
	var new_mode := int(json_data.get("mode", 0))
	if new_mode < 0 or new_mode > 2:
		return {"event": "set_ui_mode", "result": "failed", "error": "mode must be 0 (editor), 1 (stream), or 2 (mesh)"}
	Global.mode = new_mode
	return {"event": "set_ui_mode", "result": "success", "mode": Global.mode}

func _handle_simulate_input(json_data: Dictionary) -> Dictionary:
	if json_data.has("mouth_state"):
		var ms := str(json_data["mouth_state"]).to_lower()
		if ms not in ["auto", "closed", "open", "screaming"]:
			return {"event": "simulate_input", "result": "failed", "error": "mouth_state must be auto, closed, open, or screaming"}
		Global.simulated_mouth = ms
		match ms:
			"closed":
				GlobalMicAudio.has_spoken = false
				GlobalMicAudio.has_delayed = false
				Global.mouth = Global.Mouth.Closed
				Global.not_speaking.emit()
			"open":
				GlobalMicAudio.has_spoken = true
				GlobalMicAudio.has_delayed = true
				Global.mouth = Global.Mouth.Open
				Global.speaking.emit()
			"screaming":
				GlobalMicAudio.has_spoken = true
				GlobalMicAudio.has_delayed = true
				Global.mouth = Global.Mouth.Screaming
				Global.speaking.emit()
			"auto":
				GlobalMicAudio.has_spoken = false
				Global.mouth = Global.Mouth.Closed
				Global.not_speaking.emit()

	if json_data.has("blink"):
		var b = json_data["blink"]
		var bs := "auto"
		if b is bool:
			bs = "closed" if b else "open"
		else:
			bs = str(b).to_lower()
		if bs not in ["auto", "open", "closed"]:
			return {"event": "simulate_input", "result": "failed", "error": "blink must be auto, open, closed, or boolean"}
		Global.simulated_blink = bs
		for sprt in get_tree().get_nodes_in_group("Sprites"):
			if sprt != null and is_instance_valid(sprt) and sprt.has_node("%ReactionConfig"):
				var rc = sprt.get_node("%ReactionConfig")
				if bs == "auto":
					rc.apply_simulated_blink(false)
				else:
					rc.apply_simulated_blink(bs == "closed")

	return {
		"event": "simulate_input",
		"result": "success",
		"simulated_mouth": Global.simulated_mouth,
		"simulated_blink": Global.simulated_blink,
	}

func _handle_capture_screenshot(json_data: Dictionary) -> Dictionary:
	var file_path := str(json_data.get("file_path", "")).strip_edges()
	if file_path.is_empty():
		return {"event": "capture_screenshot", "result": "failed", "error": "file_path is required"}
	var base_dir := file_path.get_base_dir()
	if not base_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(base_dir)
	var source := str(json_data.get("source", "subviewport")).to_lower()
	await RenderingServer.frame_post_draw
	var img: Image = null
	if source == "window":
		img = get_viewport().get_texture().get_image()
	else:
		var sv: SubViewport = null
		if Global.viewport != null and is_instance_valid(Global.viewport):
			sv = Global.viewport.get_node_or_null("SubViewport")
		if sv != null:
			img = sv.get_texture().get_image()
		else:
			img = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return {"event": "capture_screenshot", "result": "failed", "error": "captured image is empty"}
	var err := img.save_png(file_path)
	if err != OK:
		return {"event": "capture_screenshot", "result": "failed", "error": "failed to save png: " + str(err)}
	return {
		"event": "capture_screenshot",
		"result": "success",
		"file_path": file_path,
		"width": img.get_width(),
		"height": img.get_height(),
	}

