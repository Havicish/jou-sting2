extends Node

class_name Arena

var size: Vector2 = Vector2(4000, 4000)
var objects: Array = []
var push_force: float = 2.0

func add_object(obj) -> void:
  objects.append(obj)

func remove_object(obj) -> void:
  objects.erase(obj)
  if not Multiplayer.is_client and obj in ObjectSyncing.objects:
    ObjectSyncing.remove_object(obj)

func update(delta: float) -> void:
  for obj in objects:
    if "update" in obj:
      # print(obj.update)
      obj.update(delta)
  for obj in objects:
    if "position" in obj and "velocity" in obj:
      var pos = obj.position + obj.velocity * delta
      if pos.x < -size.x / 2:
        obj.position.x = -size.x / 2
        obj.velocity.x *= -push_force
      elif pos.x > size.x / 2:
        obj.position.x = size.x / 2
        obj.velocity.x *= -push_force
      if pos.y < -size.y / 2:
        obj.position.y = -size.y / 2
        obj.velocity.y *= -push_force
      elif pos.y > size.y / 2:
        obj.position.y = size.y / 2
        obj.velocity.y *= -push_force

func render(canvas) -> void:
  for i in range(-size.x / 2, size.x / 2, 100):
    for j in range(-size.y / 2, size.y / 2, 100):
      # if (i + j) % 200 == 0:
      canvas.draw_rect(Rect2(Vector2(i - 2, j - 2), Vector2(4, 4)), Color(1, 1, 1, 0.5))
  canvas.draw_rect(Rect2(-size / 2, size), Color(1, 1, 1), false, 4)
  for obj in objects:
    if "render" in obj:
      obj.render(canvas)
