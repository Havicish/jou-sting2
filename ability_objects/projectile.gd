extends Node

class_name Projectile

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var arena: Arena

func _init(_arena) -> void:
  arena = _arena

func update(delta: float) -> void:
  position += velocity * delta

func render(canvas) -> void:
  if not canvas:
    return

  canvas.draw_circle(position, 5, Color(1, 0, 0))