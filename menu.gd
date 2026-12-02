extends Node

class_name Menu

var objects: Array = []
var is_visible: bool = false
var viewport: Viewport
var last_button_down: bool = false
var last_window_size: Vector2 = Vector2.ZERO
var dropdown: Dropdown = null

# Controls
var toggle_menu_key = KEY_ESCAPE

func _init(_viewport: Viewport) -> void:
  viewport = _viewport

  var box = Box.new()
  box.background_color = Color(0.1, 0.1, 0.1, 0.8)
  box.outline_color = Color(1, 1, 1)
  box.name = "Main Box"
  objects.append(box)

  dropdown = Dropdown.new()
  dropdown.position = Vector2(-100, -25)
  dropdown.options = ["Room Stuff", "Abilities", "Settings"]
  dropdown.on_change = Callable(self, "_on_dropdown_changed")
  dropdown.name = "Main Dropdown"
  objects.append(dropdown)

  objects.append(RoomStuffMenu.new())
  objects.append(MAbilitiesMenu.new())

func _on_dropdown_changed(index: int, label: String) -> void:
  print("Dropdown changed: ", index, label)

func update(delta: float) -> void:
  if Input.is_key_pressed(toggle_menu_key) and not last_button_down:
    is_visible = not is_visible
    for obj in objects:
      if "disabled" in obj:
        obj.disabled = not is_visible
  last_button_down = Input.is_key_pressed(toggle_menu_key)

  if not is_visible:
    return

  for obj in objects:
    if obj.has_method("update"):
      if obj.name in dropdown.options:
        if dropdown.options[dropdown.selected_index] == obj.name:
          obj.update(delta, viewport)
      else:
        obj.update(delta, viewport)

  var window_size = viewport.get_visible_rect().size
  if window_size != last_window_size:
    window_resize(window_size)
    last_window_size = window_size

func render(canvas) -> void:
  if not canvas:
    return

  if not is_visible:
    return

  for obj in objects:
    if obj.has_method("render"):
      if obj.name in dropdown.options:
        if dropdown.options[dropdown.selected_index] == obj.name:
          obj.render(canvas)
      else:
        obj.render(canvas)

func get_object_by_name(_name: String) -> Object:
  for obj in objects:
    if obj.name == _name:
      return obj
  return null

func window_resize(size: Vector2) -> void:
  var box = get_object_by_name("Main Box")
  if box:
    box.size = Vector2(size.x / 4, size.y / 1.5)
    box.position = -box.size / 2

  if dropdown:
    dropdown.position = Vector2(-100, -25)
    if box:
      dropdown.size = Vector2(box.size.x / 1.5, 50)
      dropdown.text_size = int(dropdown.size.y / 2.0)
      dropdown.position = Vector2(-dropdown.size.x / 2, -box.size.y / 2 + 10)
