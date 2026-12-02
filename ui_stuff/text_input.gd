extends Node

class_name TextInput

var position: Vector2 = Vector2.ZERO
var size: Vector2 = Vector2(200, 50)
var background_color: Color = Color(0.2, 0.2, 0.2)
var outline_color: Color = Color(1, 1, 1)
var outline_thickness: float = 2.0
var corner_radius: float = 15.0
var text: String = ""
var hint: String = "Enter text..."
var is_focused: bool = false
var text_color: Color = Color(1, 1, 1)
var hint_color: Color = Color(0.6, 0.6, 0.6)
var caret_color: Color = Color(1, 1, 1)
var text_size: int = 22
var max_length: int = 128
var padding: float = 12.0
var caret_index: int = 0
var show_caret: bool = true
var blink_interval: float = 0.45
var blink_timer: float = 0.0
var last_mouse_down: bool = false
var on_submit: Callable
var font: SystemFont = SystemFont.new()
var _key_state: Dictionary = {}

# --- key repeat ---
var repeat_delay: float = 0.4      # seconds held before repeating starts
var repeat_interval: float = 0.035 # seconds between repeats once started
var _hold_time: Dictionary = {}
var _delta: float = 0.0

var _char_key_map := {
  KEY_A: "a", KEY_B: "b", KEY_C: "c", KEY_D: "d", KEY_E: "e", KEY_F: "f", KEY_G: "g",
  KEY_H: "h", KEY_I: "i", KEY_J: "j", KEY_K: "k", KEY_L: "l", KEY_M: "m", KEY_N: "n",
  KEY_O: "o", KEY_P: "p", KEY_Q: "q", KEY_R: "r", KEY_S: "s", KEY_T: "t", KEY_U: "u",
  KEY_V: "v", KEY_W: "w", KEY_X: "x", KEY_Y: "y", KEY_Z: "z",
  KEY_0: "0", KEY_1: "1", KEY_2: "2", KEY_3: "3", KEY_4: "4",
  KEY_5: "5", KEY_6: "6", KEY_7: "7", KEY_8: "8", KEY_9: "9",
  KEY_MINUS: "-", KEY_EQUAL: "=", KEY_BRACKETLEFT: "[", KEY_BRACKETRIGHT: "]",
  KEY_SEMICOLON: ";", KEY_APOSTROPHE: "'", KEY_COMMA: ",", KEY_PERIOD: ".",
  KEY_SLASH: "/", KEY_BACKSLASH: "\\", KEY_QUOTELEFT: "`", KEY_COLON: ":"
}

var _shift_map := {
  "1": "!", "2": "@", "3": "#", "4": "$", "5": "%",
  "6": "^", "7": "&", "8": "*", "9": "(", "0": ")",
  "-": "_", "=": "+", "[": "{", "]": "}", ";": ":",
  "'": "\"", ",": "<", ".": ">", "/": "?", "\\": "|", "`": "~"
}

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

# One-shot press (no repeat). Used for Enter and paste.
func _is_key_just_pressed(key_code: int) -> bool:
  var pressed = Input.is_key_pressed(key_code)
  var was_pressed = _key_state.get(key_code, false)
  _key_state[key_code] = pressed
  return pressed and not was_pressed

# True on the initial press, then again repeatedly while the key is held.
func _is_key_triggered(key_code: int) -> bool:
  if not Input.is_key_pressed(key_code):
    _hold_time.erase(key_code)
    return false

  if not _hold_time.has(key_code):
    _hold_time[key_code] = 0.0
    return true

  _hold_time[key_code] += _delta
  if _hold_time[key_code] >= repeat_delay + repeat_interval:
    _hold_time[key_code] -= repeat_interval
    return true

  return false

func _is_word_char(c: String) -> bool:
  return c == "_" or (c >= "0" and c <= "9") or c.to_upper() != c.to_lower()

func _prev_word_index(from: int) -> int:
  var i = from
  while i > 0 and not _is_word_char(text[i - 1]):
    i -= 1
  while i > 0 and _is_word_char(text[i - 1]):
    i -= 1
  return i

func _next_word_index(from: int) -> int:
  var i = from
  while i < text.length() and not _is_word_char(text[i]):
    i += 1
  while i < text.length() and _is_word_char(text[i]):
    i += 1
  return i

func _insert_char(character: String) -> void:
  var room = max_length - text.length()
  if room <= 0:
    return

  character = character.substr(0, room)
  text = text.substr(0, caret_index) + character + text.substr(caret_index)
  caret_index += character.length()

func _delete_range(from: int, to: int) -> void:
  from = clamp(from, 0, text.length())
  to = clamp(to, 0, text.length())
  if from >= to:
    return

  text = text.substr(0, from) + text.substr(to)
  caret_index = from

func _delete_backward(word: bool = false, to_start: bool = false) -> void:
  if caret_index <= 0:
    return

  if to_start:
    _delete_range(0, caret_index)
  elif word:
    _delete_range(_prev_word_index(caret_index), caret_index)
  else:
    _delete_range(caret_index - 1, caret_index)

func _delete_forward(word: bool = false, to_end: bool = false) -> void:
  if caret_index >= text.length():
    return

  var keep_caret = caret_index
  if to_end:
    _delete_range(caret_index, text.length())
  elif word:
    _delete_range(caret_index, _next_word_index(caret_index))
  else:
    _delete_range(caret_index, caret_index + 1)
  caret_index = keep_caret

func _paste() -> void:
  var clip = DisplayServer.clipboard_get()
  clip = clip.replace("\r", "").replace("\n", " ")
  if not clip.is_empty():
    _insert_char(clip)

func update(delta: float, viewport: Viewport) -> void:
  if not viewport:
    return

  _delta = delta
  font.font_names = PackedStringArray(["Courier New", "Courier-new"])
  font.font_weight = 700

  var mouse_pos = viewport.get_mouse_position() - viewport.get_visible_rect().size / 2
  var inside = Rect2(position, size).has_point(mouse_pos)
  var mouse_down = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
  if mouse_down and not last_mouse_down:
    is_focused = inside
    if is_focused:
      caret_index = text.length()
      show_caret = true
      blink_timer = 0.0
  last_mouse_down = mouse_down

  if not is_focused:
    _hold_time.clear()
    return

  blink_timer += delta
  if blink_timer >= blink_interval:
    blink_timer = 0.0
    show_caret = not show_caret

  var old_text = text
  var old_caret = caret_index

  var shift_pressed = Input.is_key_pressed(KEY_SHIFT)
  var ctrl_pressed = Input.is_key_pressed(KEY_CTRL)
  var meta_pressed = Input.is_key_pressed(KEY_META) # Cmd on macOS, Win key on Windows
  var alt_pressed = Input.is_key_pressed(KEY_ALT)   # Option on macOS

  var word_mod = ctrl_pressed or alt_pressed # jump / delete by word
  var line_mod = meta_pressed                # jump / delete to start or end of line
  var command_held = ctrl_pressed or meta_pressed or alt_pressed

  if _is_key_triggered(KEY_BACKSPACE):
    _delete_backward(word_mod, line_mod)
  if _is_key_triggered(KEY_DELETE):
    _delete_forward(word_mod, line_mod)

  if _is_key_triggered(KEY_LEFT):
    if line_mod:
      caret_index = 0
    elif word_mod:
      caret_index = _prev_word_index(caret_index)
    else:
      caret_index = max(0, caret_index - 1)
  if _is_key_triggered(KEY_RIGHT):
    if line_mod:
      caret_index = text.length()
    elif word_mod:
      caret_index = _next_word_index(caret_index)
    else:
      caret_index = min(text.length(), caret_index + 1)

  if _is_key_triggered(KEY_HOME):
    caret_index = 0
  if _is_key_triggered(KEY_END):
    caret_index = text.length()

  if not command_held and _is_key_triggered(KEY_SPACE):
    _insert_char(" ")

  if _is_key_just_pressed(KEY_ENTER) or _is_key_just_pressed(KEY_KP_ENTER):
    if on_submit:
      on_submit.call(text)

  # Paste (Ctrl+V / Cmd+V)
  if (ctrl_pressed or meta_pressed) and _is_key_just_pressed(KEY_V):
    _paste()

  for key_code in _char_key_map.keys():
    if not _is_key_triggered(key_code):
      continue

    # Ctrl/Cmd/Alt combos are shortcuts, not typing
    if command_held:
      continue

    var base_char: String = _char_key_map[key_code]
    if shift_pressed:
      if base_char >= "a" and base_char <= "z":
        _insert_char(base_char.to_upper())
      elif _shift_map.has(base_char):
        _insert_char(_shift_map[base_char])
      else:
        _insert_char(base_char)
    else:
      _insert_char(base_char)

  caret_index = clamp(caret_index, 0, text.length())

  # Keep the caret solid while typing or moving
  if text != old_text or caret_index != old_caret:
    show_caret = true
    blink_timer = 0.0

func render(canvas) -> void:
  if not canvas:
    return

  var points = get_eight_sided_rect_packed_array()

  canvas.draw_polygon(points, [background_color])

  canvas.draw_polyline(points, outline_color, outline_thickness)

  var display_text = text if not text.is_empty() else hint
  var draw_color = text_color if not text.is_empty() else hint_color
  var baseline_y = position.y + size.y * 0.5 + text_size * 0.35
  var text_pos = Vector2(position.x + padding, baseline_y)
  canvas.draw_string(font, text_pos, display_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - padding * 2.0, text_size, draw_color)

  if is_focused and show_caret:
    var caret_x = position.x + padding + font.get_string_size(text.substr(0, caret_index), HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
    var caret_top = position.y + size.y * 0.2
    var caret_bottom = position.y + size.y * 0.8
    canvas.draw_line(Vector2(caret_x, caret_top), Vector2(caret_x, caret_bottom), caret_color, 2.0)
