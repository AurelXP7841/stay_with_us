extends SceneTree
func _initialize():
	var m = load("res://main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	m.begin()
	m.stains = 3
	m.spawn_ghosts()
	for k in 600: m._ghost_move(0.05)
	m.has_key = true; m.fuses = 3; m.power = true; m.update_goal()
	for c in m.links: assert(m.path_step(c, m.start) != c or c == m.start)
	print("TEST OK")
	quit()
