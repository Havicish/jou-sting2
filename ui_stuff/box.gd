extends Node

class_name Box

var position: Vector2 = Vector2.ZERO
var size: Vector2 = Vector2(200, 50)
var background_color: Color = Color(0.2, 0.2, 0.2)
var outline_color: Color = Color(1, 1, 1)
var outline_thickness: float = 2.0
var corner_radius: float = 15.0

func get_eight_sided_rect_packed_array() -> PackedVector2Array:
  var points = PackedVector2Array()

  points.append(position + Vector2(corner_radius, 0))
  points.append(position + Vector2(size.x - corner_radius, 0))

  points.append(position + Vector2(size.x, corner_radius))
  points.append(position + Vector2(size.x, size.y - corner_radius))

  points.append(position + Vector2(size.x - corner_radius, size.y))
  points.append(position + Vector2(corner_radius, size.y))

  points.append(position + Vector2(0, size.y - corner_radius))
  points.append(position + Vector2(0, corner_radius))

  points.append(position + Vector2(corner_radius, 0))

  return points

func render(canvas) -> void:
  if not canvas:
    return

  var points = get_eight_sided_rect_packed_array()

  canvas.draw_polygon(points, [background_color])

  canvas.draw_polyline(points, outline_color, outline_thickness)
