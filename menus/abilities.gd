extends Node

class_name MAbilitiesMenu

var text_label_0: TextLabel = TextLabel.new()
var text_label_1: TextLabel = TextLabel.new()

var ability_0: Dropdown = Dropdown.new()
var ability_1: Dropdown = Dropdown.new()

var reset_button: GameButton = GameButton.new()

var abilities = []

func _init() -> void:
  name = "Abilities"

  for cls in ProjectSettings.get_global_class_list():
    if cls["class"].begins_with("Abil") and cls["class"] != "Ability":
      # add spaces between words in the class name (e.g. "AbilDash" becomes "Abil Dash")
      var class_name_with_spaces = cls["class"].capitalize().replace("Abil", "").strip_edges()
      abilities.append(class_name_with_spaces)
  # sort by name length
  for i in range(abilities.size()):
    for j in range(i + 1, abilities.size()):
      if abilities[i].length() > abilities[j].length():
        var temp = abilities[i]
        abilities[i] = abilities[j]
        abilities[j] = temp

  text_label_0.position = Vector2(-125, -50)
  text_label_0.size = Vector2(250, 50)
  text_label_0.alignment = HORIZONTAL_ALIGNMENT_CENTER
  text_label_0.text = "Ability 1:"

  ability_0.position = Vector2(-200, -35)
  ability_0.size = Vector2(400, 50)
  ability_0.options = abilities
  ability_0.on_change = func(index: int, _label: String) -> void:
    if index >= 0 and index < abilities.size():
      Main.player.wanted_abilities[0] = load("res://abilities/" + abilities[index].replace(" ", "").to_lower() + ".gd")

  text_label_1.position = Vector2(-125, 50)
  text_label_1.size = Vector2(250, 50)
  text_label_1.alignment = HORIZONTAL_ALIGNMENT_CENTER
  text_label_1.text = "Ability 2:"

  ability_1.position = Vector2(-200, 65)
  ability_1.size = Vector2(400, 50)
  ability_1.options = abilities
  ability_1.on_change = func(index: int, _label: String) -> void:
    if index >= 0 and index < abilities.size():
      Main.player.wanted_abilities[1] = load("res://abilities/" + abilities[index].replace(" ", "").to_lower() + ".gd")

  reset_button.position = Vector2(-50, 150)
  reset_button.size = Vector2(100, 50)
  reset_button.text = "Respawn"
  reset_button.on_click = func() -> void:
    Main.player.respawn()

  Main.player.wanted_abilities = [AbilDash, AbilDash]

func update(delta: float, viewport) -> void:
  if not viewport:
    return

  ability_0.update(delta, viewport)
  ability_1.update(delta, viewport)
  reset_button.update(delta, viewport)

func render(canvas) -> void:
  if not canvas:
    return

  text_label_0.render(canvas)
  text_label_1.render(canvas)
  reset_button.render(canvas)
  ability_0.render(canvas)
  ability_1.render(canvas)
  if ability_0.is_open:
    ability_0.render(canvas)
