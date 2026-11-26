extends Node

class_name Camera

var position: Vector2 = Vector2.ZERO
var zoom: float = 1.0
var rotation: float = 0.0

func _init() -> void:
  pass

func get_transform() -> Transform2D:
  var transform = Transform2D.IDENTITY
  transform = transform.translated(-position)
  transform = transform.rotated(rotation)
  transform = transform.scaled(Vector2(zoom, zoom))
  return transform
