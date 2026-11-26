extends Node

class_name ScrollFrame

var position: Vector2 = Vector2.ZERO
var size: Vector2 = Vector2(320, 220)
var content_height: float = 0.0
var scroll_offset: float = 0.0
var scroll_speed: float = 24.0
var lines: Array[String] = []
var line_height: float = 22.0
var text_size: int = 18
var visible_padding: float = 12.0
var text_color: Color = Color(0.95, 0.95, 0.95)
var text_margin_x: float = 10.0
var text_margin_y: float = 22.0
var hovered: bool = false
var background_color: Color = Color(0.08, 0.08, 0.08, 0.9)
var outline_color: Color = Color(0.8, 0.8, 0.8, 1.0)
var outline_thickness: float = 2.0
var corner_radius: float = 15.0
var _font: SystemFont = SystemFont.new()
var _last_pageup_down: bool = false
var _last_pagedown_down: bool = false
var _dragging_thumb: bool = false
var _drag_thumb_offset_y: float = 0.0
var _last_left_mouse_down: bool = false
var _last_wheel_up_down: bool = false
var _last_wheel_down_down: bool = false

func _init() -> void:
  _font.font_names = PackedStringArray(["Courier New", "Courier-new"])

func _max_scroll() -> float:
  return max(0.0, content_height - size.y)

func _refresh_content_height() -> void:
  content_height = lines.size() * line_height + visible_padding
  scroll_offset = clamp(scroll_offset, 0.0, _max_scroll())

func _get_scrollbar_metrics() -> Dictionary:
  var max_scroll = _max_scroll()
  var track_x = position.x + size.x - 8
  var track_top = position.y + 6
  var track_bottom = position.y + size.y - 6
  var track_height = max(1.0, track_bottom - track_top)
  var thumb_ratio = clamp(size.y / max(content_height, 1.0), 0.08, 1.0)
  var thumb_height = track_height * thumb_ratio
  var t = 0.0
  if max_scroll > 0.0:
    t = scroll_offset / max_scroll
  var thumb_start = track_top + (track_height - thumb_height) * t
  var thumb_end = thumb_start + thumb_height

  return {
    "max_scroll": max_scroll,
    "track_x": track_x,
    "track_top": track_top,
    "track_bottom": track_bottom,
    "track_height": track_height,
    "thumb_height": thumb_height,
    "thumb_start": thumb_start,
    "thumb_end": thumb_end
  }

func _set_scroll_from_thumb_y(mouse_y: float) -> void:
  var m = _get_scrollbar_metrics()
  var max_scroll = m["max_scroll"]
  if max_scroll <= 0.0:
    scroll_offset = 0.0
    return

  var track_top = m["track_top"]
  var track_height = m["track_height"]
  var thumb_height = m["thumb_height"]
  var thumb_start = clamp(mouse_y - _drag_thumb_offset_y, track_top, track_top + track_height - thumb_height)
  var t = 0.0
  if track_height > thumb_height:
    t = (thumb_start - track_top) / (track_height - thumb_height)
  scroll_offset = t * max_scroll

func add_line(value: String, auto_scroll: bool = true) -> void:
  lines.append(value)
  _refresh_content_height()
  if auto_scroll:
    scroll_offset = _max_scroll()

func clear_lines() -> void:
  lines.clear()
  _refresh_content_height()

func set_lines(new_lines: Array, auto_scroll: bool = false) -> void:
  lines.clear()
  for line in new_lines:
    lines.append(str(line))
  _refresh_content_height()
  if auto_scroll:
    scroll_offset = _max_scroll()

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

func update(_delta: float, viewport: Viewport) -> void:
  if not viewport:
    return

  var mouse_pos = viewport.get_mouse_position() - viewport.get_visible_rect().size / 2
  hovered = Rect2(position, size).has_point(mouse_pos)

  var pageup_down = Input.is_key_pressed(KEY_PAGEUP)
  var pagedown_down = Input.is_key_pressed(KEY_PAGEDOWN)
  var left_mouse_down = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
  var wheel_up_down = Input.is_mouse_button_pressed(MOUSE_BUTTON_WHEEL_UP)
  var wheel_down_down = Input.is_mouse_button_pressed(MOUSE_BUTTON_WHEEL_DOWN)

  var metrics = _get_scrollbar_metrics()
  var thumb_rect = Rect2(Vector2(metrics["track_x"] - 7, metrics["thumb_start"]), Vector2(14, metrics["thumb_height"]))
  var track_rect = Rect2(Vector2(metrics["track_x"] - 9, metrics["track_top"]), Vector2(18, metrics["track_height"]))

  if hovered:
    if pageup_down and not _last_pageup_down:
      handle_scroll_input(1.0)
    if pagedown_down and not _last_pagedown_down:
      handle_scroll_input(-1.0)
    if wheel_up_down and not _last_wheel_up_down:
      handle_scroll_input(1.0)
    if wheel_down_down and not _last_wheel_down_down:
      handle_scroll_input(-1.0)

    if left_mouse_down and not _last_left_mouse_down:
      if thumb_rect.has_point(mouse_pos):
        _dragging_thumb = true
        _drag_thumb_offset_y = mouse_pos.y - float(metrics["thumb_start"])
      elif track_rect.has_point(mouse_pos):
        _dragging_thumb = true
        _drag_thumb_offset_y = float(metrics["thumb_height"]) * 0.5
        _set_scroll_from_thumb_y(mouse_pos.y)

  if _dragging_thumb and left_mouse_down:
    _set_scroll_from_thumb_y(mouse_pos.y)

  _last_pageup_down = pageup_down
  _last_pagedown_down = pagedown_down
  _last_wheel_up_down = wheel_up_down
  _last_wheel_down_down = wheel_down_down
  _last_left_mouse_down = left_mouse_down

  if _dragging_thumb and not left_mouse_down:
    _dragging_thumb = false

func handle_scroll_input(scroll_delta: float) -> void:
  scroll_offset = clamp(scroll_offset - scroll_delta * scroll_speed, 0.0, _max_scroll())

func get_content_origin() -> Vector2:
  return Vector2(position.x, position.y - scroll_offset)

func render(canvas) -> void:
  if not canvas:
    return

  var frame_shape = get_eight_sided_rect_packed_array()
  canvas.draw_polygon(frame_shape, [background_color])
  canvas.draw_polyline(frame_shape, outline_color, outline_thickness)

  var origin = get_content_origin() + Vector2(text_margin_x, text_margin_y)
  var clip_top = position.y + 6
  var clip_bottom = position.y + size.y - 6
  for i in range(lines.size()):
    var line_pos = origin + Vector2(0, i * line_height)
    if line_pos.y < clip_top or line_pos.y > clip_bottom:
      continue
    canvas.draw_string(_font, line_pos, lines[i], HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, text_size, text_color)

  var max_scroll = _max_scroll()
  if max_scroll <= 0.0:
    return

  var metrics = _get_scrollbar_metrics()
  var track_x = metrics["track_x"]
  var track_top = metrics["track_top"]
  var track_bottom = metrics["track_bottom"]
  canvas.draw_line(Vector2(track_x, track_top), Vector2(track_x, track_bottom), Color(0.4, 0.4, 0.4, 0.8), 4.0)

  var thumb_start = metrics["thumb_start"]
  var thumb_end = metrics["thumb_end"]
  var thumb_color = Color(0.95, 0.95, 0.95, 1.0)
  if _dragging_thumb:
    thumb_color = Color(1, 1, 1, 1)
  canvas.draw_line(Vector2(track_x, thumb_start), Vector2(track_x, thumb_end), thumb_color, 6.0)
