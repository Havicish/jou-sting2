extends Node

class_name Projectile

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var starting_velocity: Vector2 = Vector2.ZERO
var starting_time: float = 0.0
var arena: Arena
var players = []
var peer_id: int = 0
var this_player: Player = null
var network_id: int = 0

func _init(_arena) -> void:
  arena = _arena
  starting_time = Time.get_ticks_msec() / 1000.0
  network_id = randi() % 1000000

func update(delta: float) -> void:
  if velocity != Vector2.ZERO:
    if starting_velocity == Vector2.ZERO:
      starting_velocity = velocity
  if velocity.length() > starting_velocity.length():
    velocity /= pow(1.1, delta * 60)

  position += velocity * delta + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 1000 * delta

  if Time.get_ticks_msec() / 1000.0 - starting_time > 3.0:
    arena.remove_object(self)

  if (not Multiplayer.is_host or Multiplayer.is_client) and Multiplayer.own_peer_id != 0:
    return

  if this_player == null:
    if Main.other_players.players.has(peer_id):
      this_player = Main.other_players.players[peer_id]
    else:
      return

  for other_player in players:
    if other_player.peer_id != peer_id and other_player.position.distance_to(position) < 40.0 and other_player.i_frames <= 0:
      other_player.health -= 10
      other_player.i_frames = 0.5
      other_player.last_hit_by = this_player
      other_player.velocity = Vector2.UP.rotated(velocity.angle() + PI / 2) * 1200

      arena.remove_object(self)

      Multiplayer.send_to_all_clients({
        "type": "player_hit",
        "peer_id": other_player.peer_id,
        "last_hit_by": peer_id,
        "health": other_player.health,
        "i_frames": other_player.i_frames,
        "velocity": other_player.velocity,
        "object_to_remove": network_id,
      }, true)

      break

func render(canvas) -> void:
  if not canvas:
    return

  canvas.draw_circle(position, 5, Color(1, 0, 0))
