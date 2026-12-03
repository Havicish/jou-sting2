extends Node

class_name TextLabel

var position: Vector2 = Vector2.ZERO
var size: Vector2 = Vector2(200, 50)
var text: String = "Text Label"
var font: SystemFont = SystemFont.new()
var text_size: int = 24
var text_color: Color = Color(1, 1, 1)
var alignment: int = HORIZONTAL_ALIGNMENT_LEFT

func _init() -> void:
  font.font_names = PackedStringArray(["Courier New", "Courier-new"])
  font.font_weight = 700

func render(canvas) -> void:
  if not canvas:
    return

  canvas.draw_string(font, position, text, alignment, size.x, text_size, text_color)
