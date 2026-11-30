extends Node

class_name RoomStuffMenu

const DEFAULT_JOIN_HINT: String = "Enter Room Code"

var host_button = GameButton.new()
var join_code_input = TextInput.new()
var ip_addr_input = TextInput.new()
var leave_room_button = GameButton.new()

# The address the manager started with (from the Inspector). Used when the IP box is empty.
var _default_address: String = ""

# True while a host / join attempt is in progress, so double clicks and double Enters are ignored.
var _busy: bool = false

func _init() -> void:
  name = "Room Stuff"

  host_button.text = "Host Room"
  host_button.size = Vector2(200, 50)
  host_button.position = Vector2(-host_button.size.x / 2, -host_button.size.y / 2)
  host_button.on_click = Callable(self, "_on_host_button_pressed")

  join_code_input.size = Vector2(300, 50)
  join_code_input.position = Vector2(-join_code_input.size.x / 2, host_button.position.y + host_button.size.y + 10)
  join_code_input.hint = DEFAULT_JOIN_HINT
  join_code_input.max_length = 4
  join_code_input.on_submit = Callable(self, "_on_join_code_entered")

  # Wide enough for a pasted Codespaces address (about 53 characters).
  ip_addr_input.size = Vector2(760, 50)
  ip_addr_input.position = Vector2(-ip_addr_input.size.x / 2, join_code_input.position.y + join_code_input.size.y + 10)
  ip_addr_input.hint = "Enter IP address or URL (127.0.0.1 by default)"
  ip_addr_input.on_submit = Callable(self, "_on_ip_addr_entered")

  leave_room_button.text = "Leave Room"
  leave_room_button.size = Vector2(200, 50)
  leave_room_button.position = Vector2(-leave_room_button.size.x / 2, ip_addr_input.position.y + ip_addr_input.size.y + 10)
  leave_room_button.on_click = Callable(self, "_on_leave_room_pressed")

  _default_address = Multiplayer.main_ip_addr
  Multiplayer.subscribe_to_started_hosting(_on_started_hosting)
  Multiplayer.subscribe_to_disconnected(_on_disconnected)

func update(delta: float, viewport) -> void:
  if not viewport:
    return

  host_button.update(delta, viewport)
  join_code_input.update(delta, viewport)
  ip_addr_input.update(delta, viewport)
  leave_room_button.update(delta, viewport)

func render(canvas) -> void:
  if not canvas:
    return

  host_button.render(canvas)
  join_code_input.render(canvas)
  ip_addr_input.render(canvas)
  leave_room_button.render(canvas)

func _on_leave_room_pressed() -> void:
  if not Multiplayer.is_host and not Multiplayer.is_client:
    return

  Multiplayer.disconnect_from_room()

# Copies whatever is in the IP box into the manager (or restores the default if it's empty).
# Called right before hosting / joining, so you don't have to press Enter in the IP box first.
func _apply_ip_addr() -> void:
  var typed: String = ip_addr_input.text.strip_edges()
  Multiplayer.main_ip_addr = typed if not typed.is_empty() else _default_address

# Shows a message in the room code box for a few seconds, then goes back to the normal hint.
func _show_status(message: String) -> void:
  join_code_input.text = ""
  join_code_input.hint = message
  await (Engine.get_main_loop() as SceneTree).create_timer(3.0).timeout
  join_code_input.hint = DEFAULT_JOIN_HINT

func _on_host_button_pressed() -> void:
  if _busy or Multiplayer.is_host or Multiplayer.is_client:
    return

  _busy = true
  _apply_ip_addr()
  join_code_input.text = "Hold on..."
  Multiplayer.start_as_host()

# Fires when the room exists. Shows the code for others to join with.
func _on_started_hosting(info: Dictionary) -> void:
  _busy = false
  join_code_input.text = info["room_code"]

# Fires when we get kicked out of a room, or the server can't be reached.
func _on_disconnected(_info: Dictionary) -> void:
  _busy = false
  join_code_input.text = ""

func _on_join_code_entered(code: String) -> void:
  if _busy or Multiplayer.is_host or Multiplayer.is_client:
    return

  _busy = true
  _apply_ip_addr()

  print("Joining room with code: ", code)
  var joined: bool = await Multiplayer.start_as_client(code)

  # If the server was unreachable, _on_disconnected already showed a message and cleared _busy.
  if not joined and _busy:
    _show_status("Couldn't join that room")
  _busy = false

func _on_ip_addr_entered(ip_addr: String) -> void:
  if Multiplayer.is_host or Multiplayer.is_client:
    return

  print("Setting IP address to: ", ip_addr)
  _apply_ip_addr()
