extends Ability

class_name AbilShoot

var speed: float = 1500.0

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Shoot"
  description = "Shoots a projectile in the direction the player is facing."
  cooldown = 2.5
  has_hold_option = false
  is_passive = false
  is_disabled = false
  level = 1
  on_use = Callable(self, "_on_use")
  on_level_up = Callable(self, "_on_level_up")

  Multiplayer.subscribe_to_client_messages(_on_client_message)

func _on_use() -> void:
  if Multiplayer.is_client:
    Multiplayer.send_to_host({
      "type": "shoot_ability_used",
      "peer_id": player.peer_id,
      "position": player.position,
      "rotation": player.rotation,
    }, true)
  else:
    var projectile = Projectile.new()
    projectile.position = player.position
    projectile.velocity = Vector2(cos(player.rotation - PI / 2), sin(player.rotation - PI / 2)) * speed
    projectile.peer_id = player.peer_id
    projectile.name = "Projectile"
    projectile.level = level
    ObjectSyncing.add_object(projectile)

func _on_level_up(_level: int) -> void:
  if _level == 3:
    cooldown = 1.5

func _on_client_message(peer_id: int, message: Dictionary) -> void:
  if message.has("type") and message["type"] == "shoot_ability_used":
    if player == null or player.peer_id != peer_id:
      return
    var projectile = Projectile.new()
    projectile.position = message["position"]
    projectile.velocity = Vector2(cos(message["rotation"] - PI / 2), sin(message["rotation"] - PI / 2)) * speed
    projectile.peer_id = peer_id
    projectile.name = "Projectile"
    projectile.level = level
    ObjectSyncing.add_object(projectile)
