extends Node

class SyncObject:
  var network_id: int
  var peer_id: int # The peer_id of the player that owns this object, if applicable
  var who_knows: Array = [] # List of peer_ids that know about this object
  var custom_props: Dictionary = {}

func _process(delta: float) -> void:
  pass