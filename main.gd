extends Node2D

var camera = Camera.new()
var arena: Arena = Arena.new()
var menu: Menu
var other_players: OtherPlayers = OtherPlayers.new(arena)
var player: Player = Player.new(camera, arena, other_players)

var deltas = []
var ping: float = 0.0
var time_since_last_ping: float = 0.0

var abilities = []

func _ready() -> void:
  arena.add_object(player)
  player.is_client = true
  menu = Menu.new(get_viewport())

  for cls in ProjectSettings.get_global_class_list():
    if cls["class"].begins_with("Abil"):
      var script = load(cls["path"])
      abilities.append(script.new(arena, null))

  Multiplayer.subscribe_to_client_messages(_on_client_message)
  Multiplayer.subscribe_to_host_messages(_on_host_message)

func _on_client_message(peer_id: int, message: Dictionary) -> void:
  if message.has("type") and message["type"] == "ping":
    Multiplayer.send_to_client(peer_id, {"type": "pong"}, false)
  elif message.has("type") and message["type"] == "pong":
    ping = time_since_last_ping

func _on_host_message(_host_id: int, message: Dictionary) -> void:
  if message.has("type") and message["type"] == "ping":
    Multiplayer.send_to_host({"type": "pong"}, false)
  elif message.has("type") and message["type"] == "pong":
    ping = time_since_last_ping

var last_delta: float = 0.0
func _process(delta: float) -> void:
  last_delta = delta
  arena.update(delta)
  menu.update(delta)

  deltas.append(delta)
  if deltas.size() > 60:
    deltas.pop_at(0)

  if Multiplayer.is_client:
    time_since_last_ping += delta
    if time_since_last_ping >= 1.0:
      Multiplayer.send_to_host({"type": "ping"}, false)
      time_since_last_ping = 0.0

  queue_redraw()

func get_fps() -> float:
  if deltas.size() == 0:
    return 0.0
  var avg_delta = 0.0
  for d in deltas:
    avg_delta += d
  avg_delta /= deltas.size()
  return 1.0 / avg_delta

func _draw() -> void:
  draw_rect(Rect2(-get_viewport_rect().size / 2, get_viewport_rect().size), Color(0, 0, 0))
  draw_string(ThemeDB.fallback_font, Vector2(-get_viewport_rect().size.x / 2 + 10, -get_viewport_rect().size.y / 2 + 20), "FPS: " + str(ceil(get_fps())).split(".")[0])
  draw_string(ThemeDB.fallback_font, Vector2(-get_viewport_rect().size.x / 2 + 10, -get_viewport_rect().size.y / 2 + 40), "Ping: " + str(ceil(ping * 1000)).split(".")[0] + " ms")

  var camera_transform = camera.get_transform()
  draw_set_transform_matrix(camera_transform)

  arena.render(self)

  draw_set_transform_matrix(Transform2D.IDENTITY)

  menu.render(self)
