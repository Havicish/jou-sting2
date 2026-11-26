extends Ability

class_name AbilDash

var power: float = 1500.0

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Dash"
  description = "A short and simple dash."
  cooldown = 3.0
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
  player.velocity = Vector2(sin(player.rotation), -cos(player.rotation)) * power

func _on_level_up(_level: int) -> void:
  if _level == 3:
    cooldown = 2.0