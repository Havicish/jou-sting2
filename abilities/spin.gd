extends Ability

class_name AbilSpin

func _init(_arena, _player) -> void:
  arena = _arena
  player = _player
  name = "Spin"
  description = "Flips you 180 degrees instantly."
  cooldown = 0.25
  has_hold_option = false
  is_passive = false
  is_disabled = false
  level = 1
  on_use = Callable(self, "_on_use")
  on_level_up = Callable(self, "_on_level_up")

func _on_use() -> void:
  player.rotation += PI
