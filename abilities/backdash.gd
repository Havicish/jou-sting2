extends Ability

class_name AbilBackDash

var power: float = 2700.0

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Back Dash"
  description = "A short and simple backwards dash."
  cooldown = 3.0
  has_hold_option = false
  is_passive = false
  is_disabled = false
  level = 1
  on_use = Callable(self, "_on_use")
  on_level_up = Callable(self, "_on_level_up")

func _on_use() -> void:
  player.velocity = Vector2(sin(player.rotation), -cos(player.rotation)) * -power

func _on_level_up(_level: int) -> void:
  if level == 2:
    power = 3000.0
  elif level == 3:
    power = 5000.0