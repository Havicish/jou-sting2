extends Node

class_name RoomStuffMenu

var host_button = GameButton.new()
var join_code_input = TextInput.new()
var ip_addr_input = TextInput.new()

func _init() -> void:
  name = "RoomStuffMenu"

  host_button.text = "Host Room"
  host_button.size = Vector2(200, 50)
  host_button.position = Vector2(-host_button.size.x / 2, -host_button.size.y / 2)
  host_button.on_click = Callable(self, "_on_host_button_pressed")

  join_code_input.size = Vector2(300, 50)
  join_code_input.position = Vector2(-join_code_input.size.x / 2, host_button.position.y + host_button.size.y + 10)
  join_code_input.hint = "Enter Room Code"
  join_code_input.max_length = 4
  join_code_input.on_submit = Callable(self, "_on_join_code_entered")

  ip_addr_input.size = Vector2(600, 50)
  ip_addr_input.position = Vector2(-ip_addr_input.size.x / 2, join_code_input.position.y + join_code_input.size.y + 10)
  ip_addr_input.hint = "Enter IP Address (127.0.0.1 by default)"
  ip_addr_input.on_submit = Callable(self, "_on_ip_addr_entered")

func update(delta: float, viewport) -> void:
  if not viewport:
    return

  host_button.update(delta, viewport)
  join_code_input.update(delta, viewport)
  ip_addr_input.update(delta, viewport)

func render(canvas) -> void:
  if not canvas:
    return

  host_button.render(canvas)
  join_code_input.render(canvas)
  ip_addr_input.render(canvas)

func _on_host_button_pressed() -> void:
  Multiplayer.start_as_host()

  join_code_input.text = "Hold on..."

  while Multiplayer.current_room_code == "":
    await Engine.get_main_loop().create_timer(0.1).timeout

  join_code_input.text = Multiplayer.current_room_code

func _on_join_code_entered(code: String) -> void:
  if Multiplayer.is_host or Multiplayer.is_client:
    return
    
  print("Joining room with code: ", code)
  Multiplayer.start_as_client(code)

func _on_ip_addr_entered(ip_addr: String) -> void:
  if Multiplayer.is_host or Multiplayer.is_client:
    return

  Multiplayer.main_ip_addr = ip_addr