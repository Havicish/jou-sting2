extends Node

class_name Projectile

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var starting_velocity: Vector2 = Vector2.ZERO
var starting_time: float = 0.0
var arena: Arena
var peer_id: int = 0

func _init(_arena) -> void:
  arena = _arena
  starting_time = Time.get_ticks_msec() / 1000.0

func update(delta: float) -> void:
  if velocity != Vector2.ZERO:
    if starting_velocity == Vector2.ZERO:
      starting_velocity = velocity
  if velocity.length() > starting_velocity.length():
    velocity /= pow(1.1, delta * 60)

  position += velocity * delta

  if Time.get_ticks_msec() / 1000.0 - starting_time > 3.0:
    arena.remove_object(self)

func render(canvas) -> void:
  if not canvas:
    return

  canvas.draw_circle(position, 5, Color(1, 0, 0))