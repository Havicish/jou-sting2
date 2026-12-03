extends Node

class_name Projectile

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var starting_velocity: Vector2 = Vector2.ZERO
var starting_time: float = 0.0
var peer_id: int = 0
var this_player: Player = null
var level: int = 1

func _init() -> void:
  starting_time = Time.get_ticks_msec() / 1000.0

func update(delta: float) -> void:
  if velocity != Vector2.ZERO:
    if starting_velocity == Vector2.ZERO:
      starting_velocity = velocity
  if velocity.length() > starting_velocity.length():
    velocity /= pow(1.1, delta * 60)

  position += velocity * delta

  if Time.get_ticks_msec() / 1000.0 - starting_time > 3.0:
    Main.arena.remove_object(self)

  if (not Multiplayer.is_host or Multiplayer.is_client) and Multiplayer.own_peer_id != 0:
    return

  if this_player == null:
    if Main.other_players.players.has(peer_id):
      this_player = Main.other_players.players[peer_id]
    else:
      return

  if level > 1:
    var closest_player: Player = null
    var closest_distance: float = 1000.0
    for idx in Main.other_players.players:
      var other_player: Player = Main.other_players.players[idx]
      if other_player == null:
        continue
      if not ("peer_id" in other_player):
        continue
      if other_player.peer_id == peer_id:
        continue
      var distance = other_player.position.distance_to(position)
      if distance < closest_distance:
        closest_distance = distance
        closest_player = other_player
    if closest_player != null:
      var direction = (closest_player.position - position).normalized()
      velocity = velocity.lerp(direction * starting_velocity.length(), 0.06 * delta * 60)
      velocity = velocity.normalized() * starting_velocity.length()

  if not Multiplayer.is_host:
    return

  for idx in Main.other_players.players:
    var other_player: Player = Main.other_players.players[idx]
    if other_player == null:
      continue
    if not ("peer_id" in other_player):
      continue
    if other_player.peer_id != peer_id and other_player.position.distance_to(position) < 40.0 and other_player.i_frames <= 0 and other_player.hit_cooldown <= 0 and other_player.health > 0:
      other_player.health -= 10
      other_player.i_frames = 0.5
      other_player.hit_cooldown = 0.5
      other_player.last_hit_by = this_player
      other_player.velocity = Vector2.UP.rotated(velocity.angle() + PI / 2) * 1200

      Main.arena.remove_object(self)

      Multiplayer.send_to_all_clients({
        "type": "player_hit",
        "peer_id": other_player.peer_id,
        "last_hit_by": peer_id,
        "health": other_player.health,
        "i_frames": other_player.i_frames,
        "velocity": other_player.velocity,
      }, true)

      break

func render(canvas) -> void:
  if not canvas:
    return

  canvas.draw_circle(position, 5, Color(1, 0, 0))
