extends Ability

class_name AbilSidestep

var power: float = 1500.0

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Sidestep"
  description = "Moves the player sideways randomly left or right."
  cooldown = 3.5
  has_hold_option = false
  is_passive = false
  is_disabled = false
  level = 1
  on_use = Callable(self, "_on_use")
  on_level_up = Callable(self, "_on_level_up")

func _on_use() -> void:
  if level == 1:
    power = 1500.0
  elif level == 2:
    power = 2000.0
  elif level == 3:
    power = 3000.0

  var rot = (PI / 2 if randf() < 0.5 else -PI / 2) + player.rotation
  player.velocity = Vector2(sin(rot), -cos(rot)) * power

func _on_level_up(_level: int) -> void:
  if _level == 3:
    cooldown = 2.0