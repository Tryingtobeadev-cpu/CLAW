class_name Agent
extends CharacterBody3D
## Common base for anything that can tag / be tagged (the VR player and the bots).

enum Role { RUNNER, TAGGER, OUT }

var role: Role = Role.RUNNER
var frozen := false          ## can't move at all (countdowns, knocked out)
var tag_reach := 0.8         ## how close a tag point has to get to a victim's hit point
var speed_mult := 1.0
var net_id := 0              ## id used in network snapshots
var display_name := ""
var hue := 0.0


func set_role(new_role: Role) -> void:
	role = new_role
	_on_role_changed()


func _on_role_changed() -> void:
	pass


## Points that can TAG others (hands for the player, body for bots).
func get_tag_points() -> Array[Vector3]:
	return [global_position]


## Points that can BE tagged.
func get_hit_points() -> Array[Vector3]:
	return [global_position]


## Where bots should aim when chasing / fleeing this agent.
func get_focus_position() -> Vector3:
	return global_position
