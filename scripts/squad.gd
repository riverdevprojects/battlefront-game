extends RefCounted
## Shared knowledge. On first contact one droid holds the angle and the rest go around.

var droids: Array = []
var nav
var last_known := Vector3.ZERO
var last_seen_at := -100.0

func has_contact() -> bool:
	return Fx.clock - last_seen_at < 8.0

func report(pos: Vector3, spotter) -> void:
	var fresh := not has_contact()
	last_known = Vector3(pos.x, 0, pos.z)
	last_seen_at = Fx.clock
	if not fresh:
		return
	var flankers := 0
	for d in droids:
		if d == spotter or d.health <= 0.0 or d.sees:
			continue
		if d.global_position.distance_to(spotter.global_position) > 16.0:
			continue
		if flankers < 2:
			flankers += 1
			d.set_state(d.S.FLANK)
			d.go(last_known, nav.flank_path(d.global_position, last_known, spotter.global_position))
		else:
			d.set_state(d.S.INVESTIGATE)
			d.go(last_known)
