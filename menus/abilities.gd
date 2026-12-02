extends Node

class_name MAbilitiesMenu

var text_label_0: TextLabel = TextLabel.new()
var text_label_1: TextLabel = TextLabel.new()

var ability_0: Dropdown = Dropdown.new()
var ability_1: Dropdown = Dropdown.new()

var abilities = []

func _init() -> void:
  name = "Abilities"

  for cls in ProjectSettings.get_global_class_list():
    if cls["class"].begins_with("Abil") and cls["class"] != "Ability":
      # add spaces between words in the class name (e.g. "AbilDash" becomes "Abil Dash")
      var class_name_with_spaces = cls["class"].capitalize().replace("Abil", "").strip_edges()
      abilities.append(class_name_with_spaces)

  text_label_0.position = Vector2(-125, 50)
  text_label_0.size = Vector2(250, 50)
  text_label_0.alignment = HORIZONTAL_ALIGNMENT_CENTER
  text_label_0.text = "Ability 1:"

  ability_0.position = Vector2(50, 50)
  ability_0.size = Vector2(200, 50)
  ability_0.options = abilities

  text_label_1.position = Vector2(-125, 150)
  text_label_1.size = Vector2(250, 50)
  text_label_1.alignment = HORIZONTAL_ALIGNMENT_CENTER
  text_label_1.text = "Ability 2:"

  ability_1.position = Vector2(50, 150)
  ability_1.size = Vector2(200, 50)
  ability_1.options = ["Dash", "Back Dash", "Spin", "Shoot"]

func update(delta: float, viewport) -> void:
  if not viewport:
    return

  ability_0.update(delta, viewport)
  ability_1.update(delta, viewport)

func render(canvas) -> void:
  if not canvas:
    return

  text_label_0.render(canvas)
  text_label_1.render(canvas)
  ability_0.render(canvas)
  ability_1.render(canvas)
  if ability_0.is_open:
    ability_0.render(canvas)