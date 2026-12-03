class_name Ability

var name: String = "Ability"
var description: String = "This is an ability."
var cooldown: float = 5.0
var last_used_time: float = -1.0
var is_passive: bool = false
var is_disabled: bool = false
var has_hold_option: bool = false
var level: int = 1
var arena: Arena
var player: Player

var on_use: Callable
var pasv_on_activate: Callable
var pasv_on_deactivate: Callable
var on_level_up: Callable

func use() -> void:
  if is_disabled:
    return

  var current_time = Time.get_ticks_msec() / 1000.0
  if last_used_time < 0 or current_time - last_used_time >= cooldown:
    last_used_time = current_time
    if on_use:
      on_use.call()

func held() -> void:
  if is_disabled:
    return

  if on_use and has_hold_option:
    on_use.call()

func passive_activate() -> void:
  if not is_passive:
    return

  if pasv_on_activate:
    pasv_on_activate.call()

func passive_deactivate() -> void:
  if not is_passive:
    return

  if pasv_on_deactivate:
    pasv_on_deactivate.call()

func level_up() -> void:
  level += 1

  if level > 3:
    level = 3
  elif on_level_up:
    on_level_up.call(level)

func get_cooldown_remaining_normalized() -> float:
  if last_used_time < 0:
    return 0.0

  var current_time = Time.get_ticks_msec() / 1000.0
  var elapsed_time = current_time - last_used_time
  return min(max(0.000000001, cooldown - elapsed_time) / cooldown, 1.0)

func set_cooldown_remaining_normalized(normalized_value: float) -> void:
  var current_time = Time.get_ticks_msec() / 1000.0
  last_used_time = current_time - (cooldown * (1.0 - normalized_value))