extends Ability

class_name AbilShoot

var speed: float = 15.0

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Shoot"
  description = "Shoots a projectile in the direction the player is facing."
  cooldown = 4.0
  has_hold_option = false
  is_passive = false
  is_disabled = false
  level = 1
  on_use = Callable(self, "_on_use")
  on_level_up = Callable(self, "_on_level_up")

  # Multiplayer.subscribe_to_started_hosting(_on_started_hosting)

func _on_use() -> void:
  if Multiplayer.is_client:
    Multiplayer.send_to_host({
      "type": "shoot_ability_used",
      "peer_id": player.peer_id,
      "position": player.position,
      "rotation": player.rotation,
    }, true)
  elif Multiplayer.is_host:
    _network_done(player.position, player.rotation)

func _network_done(position, rotation) -> void:
  var projectile = Projectile.new(arena)
  projectile.position = position
  projectile.velocity = Vector2(cos(rotation), sin(rotation)) * speed
  projectile.name = "Projectile"
  arena.add_object(projectile)

func _on_level_up(_level: int) -> void:
  if _level == 3:
    cooldown = 3.0

func _on_started_hosting() -> void:
  Multiplayer.subscribe_to_client_messages(_on_client_message)

func _on_client_message(peer_id: int, message: Dictionary) -> void:
  if message.has("type") and message["type"] == "shoot_ability_used" and message.has("peer_id") and message["peer_id"] == player.peer_id:
    var position = message["position"]
    var rotation = message["rotation"]
    _network_done(position, rotation)