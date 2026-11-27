extends Node2D

var camera = Camera.new()
var arena: Arena = Arena.new()
var menu: Menu
var other_players: OtherPlayers = OtherPlayers.new(arena)
var player: Player = Player.new(camera, arena, other_players)

var deltas = []

var abilities = [
  AbilDash.new(arena, null),
  AbilBackDash.new(arena, null),
  AbilSpin.new(arena, null),
  AbilSidestep.new(arena, null),
  AbilShoot.new(arena, null),
]

func _ready() -> void:
  arena.add_object(player)
  player.is_client = true
  # for i in range(10):
  #   var bot = Player.new(camera, arena)
  #   bot.is_bot = true
  #   arena.add_object(bot)
  menu = Menu.new(get_viewport())

var last_delta: float = 0.0
func _process(delta: float) -> void:
  last_delta = delta
  arena.update(delta)
  menu.update(delta)

  deltas.append(delta)
  if deltas.size() > 60:
    deltas.pop_at(0)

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

  var camera_transform = camera.get_transform()
  draw_set_transform_matrix(camera_transform)

  arena.render(self)

  draw_set_transform_matrix(Transform2D.IDENTITY)

  menu.render(self)
