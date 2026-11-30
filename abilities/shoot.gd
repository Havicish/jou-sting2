extends Ability

class_name AbilShoot

var speed: float = 1500.0

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Shoot"
  description = "Shoots a projectile in the direction the player is facing."
  cooldown = 2.0
  has_hold_option = false
  is_passive = false
  is_disabled = false
  level = 1
  on_use = Callable(self, "_on_use")
  on_level_up = Callable(self, "_on_level_up")

  Multiplayer.subscribe_to_client_messages(_on_client_message)
  Multiplayer.subscribe_to_host_messages(_on_host_message)

func _on_use() -> void:
  if Multiplayer.is_client:
    Multiplayer.send_to_host({
      "type": "shoot_ability_used",
      "peer_id": player.peer_id,
      "position": player.position,
      "rotation": player.rotation,
    }, true)
  elif Multiplayer.is_host:
    _network_done(player.position, player.rotation, player.peer_id)
  elif not Multiplayer.is_client and not Multiplayer.is_host:
    _network_done(player.position, player.rotation, player.peer_id)

func _network_done(position, rotation, peer_id) -> void:
  var projectile = Projectile.new(arena)
  projectile.position = position
  projectile.velocity = Vector2(cos(rotation - PI / 2), sin(rotation - PI / 2)) * speed
  projectile.peer_id = peer_id
  projectile.name = "Projectile"
  arena.add_object(projectile)

  Multiplayer.send_to_all_clients({
    "type": "shoot_ability_used",
    "peer_id": peer_id,
    "position": position,
    "rotation": rotation,
    "network_id": projectile.network_id
  }, true)

  var players = []
  for obj in arena.objects:
    if obj is Player:
      players.append(obj)
  projectile.players = players

func _on_level_up(_level: int) -> void:
  if _level == 3:
    cooldown = 1.5

func _on_client_message(peer_id: int, message: Dictionary) -> void:
  if message.has("type") and message["type"] == "shoot_ability_used":
    var position = message["position"]
    var rotation = message["rotation"]
    _network_done(position, rotation, peer_id)

func _on_host_message(peer_id: int, message: Dictionary) -> void:
  if message.has("type") and message["type"] == "shoot_ability_used":
    var position = message["position"]
    var rotation = message["rotation"]
    
    var projectile = Projectile.new(arena)
    projectile.position = position
    projectile.velocity = Vector2(cos(rotation - PI / 2), sin(rotation - PI / 2)) * speed
    projectile.peer_id = peer_id
    projectile.name = "Projectile"
    projectile.network_id = message["network_id"]
    arena.add_object(projectile)
