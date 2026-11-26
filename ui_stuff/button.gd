extends Node

class_name GameButton

@warning_ignore_start("INTEGER_DIVISION")

var position: Vector2 = Vector2.ZERO
var size: Vector2 = Vector2(200, 50)
var text: String = "Button"
var hovered: bool = false
var pressed: bool = false
var on_click: Callable
var mouse_pos: Vector2 = Vector2.ZERO
var text_size: int = 20
var margin: int = 100
var font: SystemFont = SystemFont.new()
var last_mouse_down: bool = false
var disabled: bool = false

func update(_delta: float, viewport: Viewport) -> void:
  if not viewport:
    return

  if disabled:
    hovered = false
    pressed = false
    return
    
  mouse_pos = viewport.get_mouse_position()
  mouse_pos = mouse_pos - viewport.get_visible_rect().size / 2
  hovered = Rect2(position, size).has_point(mouse_pos)
  pressed = hovered and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
  font.font_names = PackedStringArray(["Courier-new"])

  if pressed and hovered and on_click and not last_mouse_down:
    on_click.call()

  last_mouse_down = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)

func get_eight_sided_rect_packed_array(corner_radius: float) -> PackedVector2Array:
  var points = PackedVector2Array()

  points.append(position + Vector2(corner_radius, 0))
  points.append(position + Vector2(size.x - corner_radius, 0))

  points.append(position + Vector2(size.x, corner_radius))
  points.append(position + Vector2(size.x, size.y - corner_radius))

  points.append(position + Vector2(size.x - corner_radius, size.y))
  points.append(position + Vector2(corner_radius, size.y))

  points.append(position + Vector2(0, size.y - corner_radius))
  points.append(position + Vector2(0, corner_radius))

  return points

func render(canvas) -> void:
  if not canvas:
    return

  var shape = get_eight_sided_rect_packed_array(15)

  var draw_color = Color(0.7, 0.7, 0.7) if hovered else Color(1, 1, 1)
  if pressed:
    draw_color = Color(0.5, 0.5, 0.5)
  canvas.draw_polygon(shape, [draw_color])

  var text_width = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
  var centered_margin = max(0, int((size.x - text_width) / 2.0))
  var safe_margin = max(0, int(size.x - text_width))

  if margin > centered_margin:
    var centered_text_pos = position + Vector2(0, size.y / 2 + text_size / 2)
    canvas.draw_string(font, centered_text_pos, text, HORIZONTAL_ALIGNMENT_CENTER, size.x, text_size, Color(0, 0, 0))
  else:
    margin = min(margin, safe_margin)
    var text_pos = position + Vector2(margin, size.y / 2 + text_size / 2)
    canvas.draw_string(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, Color(0, 0, 0))
