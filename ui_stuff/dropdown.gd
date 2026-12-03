extends Node

class_name Dropdown

var position: Vector2 = Vector2.ZERO
var size: Vector2 = Vector2(200, 36)
var options: Array = ["Option 1", "Option 2", "Option 3"]
var selected_index: int = 0
var is_open: bool = false
var hovered: bool = false
var hovered_option: int = -1
var disabled: bool = false
var corner_radius: float = 12.0
var outline_thickness: float = 2.0
var text_size: int = 24
var padding: float = 12.0

## Callback for when the selected option changes. Callback signature: func(index: int, label: String) -> void
var on_change: Callable

static var open_dropdown: Dropdown = null

var color_bg: Color = Color(1, 1, 1)
var color_bg_hover: Color = Color(0.7, 0.7, 0.7)
var color_bg_open: Color = Color(0.5, 0.5, 0.5)
var color_option_hover: Color = Color(0.7, 0.7, 0.7)
var color_outline: Color = Color(0.08, 0.08, 0.08)
var color_text: Color = Color(0, 0, 0)
var color_disabled: Color = Color(0.35, 0.35, 0.35)

var _font: SystemFont = SystemFont.new()
var _last_mouse_down: bool = false

func _main_rect() -> Rect2:
  return Rect2(position, size)

func _option_rect(index: int) -> Rect2:
  return Rect2(position + Vector2(0, size.y * (index + 1)), size)

func _row_highlight_points(rect: Rect2, index: int, total: int, radius: float) -> PackedVector2Array:
  if total <= 1:
    return _eight_sided_points(rect, radius)

  var points = PackedVector2Array()
  var x = rect.position.x
  var y = rect.position.y
  var w = rect.size.x
  var h = rect.size.y

  if index == 0:
    points.append(Vector2(x + radius, y))
    points.append(Vector2(x + w - radius, y))
    points.append(Vector2(x + w, y + radius))
    points.append(Vector2(x + w, y + h))
    points.append(Vector2(x, y + h))
    points.append(Vector2(x, y + radius))
    return points

  if index == total - 1:
    points.append(Vector2(x, y))
    points.append(Vector2(x + w, y))
    points.append(Vector2(x + w, y + h - radius))
    points.append(Vector2(x + w - radius, y + h))
    points.append(Vector2(x + radius, y + h))
    points.append(Vector2(x, y + h - radius))
    return points

  points.append(Vector2(x, y))
  points.append(Vector2(x + w, y))
  points.append(Vector2(x + w, y + h))
  points.append(Vector2(x, y + h))
  return points

func _eight_sided_points(rect: Rect2, radius: float) -> PackedVector2Array:
  var points = PackedVector2Array()

  points.append(rect.position + Vector2(radius, 0))
  points.append(rect.position + Vector2(rect.size.x - radius, 0))

  points.append(rect.position + Vector2(rect.size.x, radius))
  points.append(rect.position + Vector2(rect.size.x, rect.size.y - radius))

  points.append(rect.position + Vector2(rect.size.x - radius, rect.size.y))
  points.append(rect.position + Vector2(radius, rect.size.y))

  points.append(rect.position + Vector2(0, rect.size.y - radius))
  points.append(rect.position + Vector2(0, radius))

  return points

func _compute_hovered_option(mouse_pos: Vector2) -> int:
  if not is_open:
    return -1

  for i in range(options.size()):
    if _option_rect(i).has_point(mouse_pos):
      return i

  return -1

func update(_delta: float, viewport: Viewport) -> void:
  if not viewport:
    return

  _font.font_names = PackedStringArray(["Courier New", "Courier-new"])
  _font.font_weight = 700

  if disabled:
    hovered = false
    hovered_option = -1
    is_open = false
    return

  if open_dropdown and open_dropdown != self:
    is_open = false
    return
  if is_open:
    open_dropdown = self
  else:
    if open_dropdown == self:
      open_dropdown = null

  var mouse_pos = viewport.get_mouse_position() - viewport.get_visible_rect().size / 2
  hovered = _main_rect().has_point(mouse_pos)
  hovered_option = _compute_hovered_option(mouse_pos)

  var mouse_down = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
  if mouse_down and not _last_mouse_down:
    if hovered:
      is_open = not is_open
    elif is_open and hovered_option >= 0:
      selected_index = hovered_option
      is_open = false
      if on_change:
        on_change.call(selected_index, get_selected_text())
    else:
      is_open = false

  _last_mouse_down = mouse_down

func get_selected_text() -> String:
  if options.is_empty():
    return ""
  return str(options[clamp(selected_index, 0, options.size() - 1)])

func _draw_chevron(canvas, center: Vector2, is_expanded: bool) -> void:
  var dir = 1.0
  if is_expanded:
    dir = -1.0

  var left = center + Vector2(-6, -3 * dir)
  var mid = center + Vector2(0, 3 * dir)
  var right = center + Vector2(6, -3 * dir)
  canvas.draw_line(left, mid, color_text, 2.0)
  canvas.draw_line(mid, right, color_text, 2.0)

func select_index(index: int) -> void:
  if index < 0 or index >= options.size():
    return
  selected_index = index
  if on_change:
    on_change.call(selected_index, get_selected_text())

func select_option(option: String) -> void:
  for i in range(options.size()):
    if str(options[i]) == option:
      select_index(i)
      return

func render(canvas) -> void:
  if not canvas:
    return

  if disabled:
    return

  var main_color = color_bg
  if disabled:
    main_color = color_disabled
  elif is_open:
    main_color = color_bg_open
  elif hovered:
    main_color = color_bg_hover

  var main_shape = _eight_sided_points(_main_rect(), corner_radius)
  canvas.draw_polygon(main_shape, [main_color])
  canvas.draw_polyline(main_shape, color_outline, outline_thickness)

  var label = get_selected_text()
  var baseline = position.y + size.y * 0.5 + text_size * 0.35
  canvas.draw_string(_font, Vector2(position.x + padding, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - 34, text_size, color_text)

  var chevron_center = Vector2(position.x + size.x - 16, position.y + size.y * 0.5)
  _draw_chevron(canvas, chevron_center, is_open)

  if not is_open:
    return

  var options_rect = Rect2(position + Vector2(0, size.y), Vector2(size.x, size.y * options.size()))
  var options_shape = _eight_sided_points(options_rect, corner_radius)
  canvas.draw_polygon(options_shape, [color_bg])
  canvas.draw_polyline(options_shape, color_outline, outline_thickness)

  for i in range(options.size()):
    var rect = _option_rect(i)
    var option_color = Color(0, 0, 0, 0)
    if i == hovered_option:
      option_color = color_option_hover

    if option_color.a > 0.0:
      var option_highlight = _row_highlight_points(rect, i, options.size(), corner_radius)
      canvas.draw_polygon(option_highlight, [option_color])

    if i > 0:
      var divider_y = rect.position.y
      canvas.draw_line(Vector2(rect.position.x + 8, divider_y), Vector2(rect.position.x + rect.size.x - 8, divider_y), color_outline, 1.0)

    var option_baseline = rect.position.y + rect.size.y * 0.5 + text_size * 0.35
    canvas.draw_string(_font, Vector2(rect.position.x + padding, option_baseline), str(options[i]), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 10, text_size, color_text)
