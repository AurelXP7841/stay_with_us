extends Node3D

const N := 9
const S := 6.0
const H := 3.4
const SOUNDS := ["ambiance","pas","porte","chuchotement","stay_with_us","cri","coeur","monstre","nettoyage","interrupteur"]

var rng := RandomNumberGenerator.new()
var links := {}
var env: Environment
var sun: DirectionalLight3D
var player: CharacterBody3D
var cam: Camera3D
var torch: SpotLight3D
var hands: Node3D
var ui: CanvasLayer
var menu: Control
var info: Label
var goal: Label
var fade: ColorRect
var mats := {}
var sfx := {}
var lamps: Array[OmniLight3D] = []
var ghosts: Array = []
var blur := true
var rt := false
var playing := false
var ended := false
var stains := 0
var fuses := 0
var has_key := false
var power := false
var pitch := 0.0
var step_t := 0.0
var time := 0.0
var morgue := Vector2i(4, 2)
var exit_cell := Vector2i(4, 8)
var start := Vector2i(4, 7)

func _ready():
	rng.seed = 7842
	_materials()
	_environment()
	_maze()
	_house()
	_player()
	_items()
	_audio()
	_ui()

# ---------- matières ----------
func mat(c: Color, rough := 0.8, metal := 0.0, grain := 0.0, scale := 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if grain > 0.0:
		var noise := FastNoiseLite.new()
		noise.seed = mats.size()
		noise.frequency = grain
		noise.fractal_octaves = 5
		var t := NoiseTexture2D.new()
		t.seamless = true
		t.noise = noise
		var g := Gradient.new()
		g.set_color(0, Color(0.45, 0.42, 0.4))
		g.set_color(1, Color.WHITE)
		t.color_ramp = g
		var n := NoiseTexture2D.new()
		n.seamless = true
		n.noise = noise
		n.as_normal_map = true
		n.bump_strength = 3.0
		m.albedo_texture = t
		m.normal_enabled = true
		m.normal_texture = n
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * scale
	return m

func _materials():
	var defs := {"wall": [Color(0.36,0.31,0.24),0.9,0.0,0.02], "wall2": [Color(0.22,0.27,0.23),0.9,0.0,0.03],
		"floor": [Color(0.24,0.14,0.08),0.35,0.0,0.01], "ceil": [Color(0.3,0.28,0.26),1.0,0.0,0.02],
		"wood": [Color(0.28,0.15,0.08),0.45,0.0,0.015], "cloth": [Color(0.35,0.07,0.07),1.0,0.0,0.08],
		"sheet": [Color(0.6,0.57,0.5),1.0,0.0,0.03], "metal": [Color(0.5,0.4,0.2),0.3,1.0,0.05],
		"white": [Color(0.7,0.72,0.7),0.15,0.0,0.04], "skin": [Color(0.55,0.38,0.3),0.6,0.0,0.09],
		"dead": [Color(0.4,0.42,0.38),0.7,0.0,0.06], "blood": [Color(0.22,0.0,0.0),0.08,0.2,0.04],
		"organ": [Color(0.4,0.08,0.1),0.15,0.0,0.1], "black": [Color(0.005,0.005,0.005),1.0,0.0,0.0]}
	for k in defs:
		var d: Array = defs[k]
		mats[k] = mat(d[0], d[1], d[2], d[3])

# ---------- primitives ----------
func mesh(p: Node3D, m: Mesh, pos: Vector3, mt: String, rot := Vector3.ZERO, sc := Vector3.ONE) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = m
	i.material_override = mats[mt]
	i.position = pos
	i.rotation = rot
	i.scale = sc
	p.add_child(i)
	return i

func box(p: Node3D, pos: Vector3, size: Vector3, mt: String, solid := false) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var i := mesh(p, b, pos, mt)
	if solid:
		var body := StaticBody3D.new()
		var c := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		c.shape = sh
		body.add_child(c)
		i.add_child(body)
	return i

func cyl(p: Node3D, pos: Vector3, r: float, h: float, mt: String, rot := Vector3.ZERO, top := -1.0) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.bottom_radius = r
	c.top_radius = r if top < 0 else top
	c.height = h
	return mesh(p, c, pos, mt, rot)

func ball(p: Node3D, pos: Vector3, r: float, mt: String, sc := Vector3.ONE) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	return mesh(p, s, pos, mt, Vector3.ZERO, sc)

func cap(p: Node3D, a: Vector3, b: Vector3, r: float, mt: String) -> MeshInstance3D:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = a.distance_to(b) + r * 2
	var i := mesh(p, c, (a + b) / 2, mt)
	i.basis = Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	return i

# ---------- manoir ----------
func pos_of(c: Vector2i) -> Vector3:
	return Vector3((c.x - N / 2.0 + 0.5) * S, 0, (c.y - N / 2.0 + 0.5) * S)

func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int(floor(p.x / S + N / 2.0)), 0, N - 1), clampi(int(floor(p.z / S + N / 2.0)), 0, N - 1))

func _link(a: Vector2i, b: Vector2i):
	if not links[a].has(b):
		links[a].append(b)
		links[b].append(a)

func _maze():
	for x in N:
		for y in N:
			links[Vector2i(x, y)] = []
	var stack: Array[Vector2i] = [start]
	var seen := {start: true}
	while stack:
		var c: Vector2i = stack.back()
		var nb := []
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if links.has(c + d) and not seen.has(c + d):
				nb.append(c + d)
		if nb.is_empty():
			stack.pop_back()
			continue
		var n: Vector2i = nb[rng.randi() % nb.size()]
		_link(c, n)
		seen[n] = true
		stack.append(n)
	for x in [1, 4, 7]: # longs couloirs
		for y in N - 1:
			_link(Vector2i(x, y), Vector2i(x, y + 1))
	for i in 22:
		var c := Vector2i(rng.randi() % (N - 1), rng.randi() % N)
		_link(c, c + Vector2i.RIGHT)

func wall(at: Vector3, along_x: bool, door: bool, window: bool, mt: String):
	var w := Node3D.new()
	w.position = at
	if not along_x:
		w.rotation.y = PI / 2
	add_child(w)
	if door:
		for s in [-1, 1]:
			box(w, Vector3(s * 1.95, H / 2, 0), Vector3(2.1, H, 0.25), mt, true)
			box(w, Vector3(s * 0.95, 1.25, 0), Vector3(0.12, 2.5, 0.32), "wood")
		box(w, Vector3(0, 2.95, 0), Vector3(1.8, 0.9, 0.25), mt, true)
	elif window:
		for s in [-1, 1]:
			box(w, Vector3(s * 1.85, H / 2, 0), Vector3(2.3, H, 0.3), mt, true)
		box(w, Vector3(0, 0.5, 0), Vector3(1.4, 1.0, 0.3), mt, true)
		box(w, Vector3(0, 3.1, 0), Vector3(1.4, 0.6, 0.3), mt, true)
		for k in 3:
			var plank := box(w, Vector3(0, 1.25 + k * 0.55, 0), Vector3(1.6, 0.2, 0.05), "wood")
			plank.rotation.z = rng.randf_range(-0.12, 0.12)
		var block := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(1.4, 2, 0.1)
		cs.shape = sh
		cs.position.y = 1.9
		block.add_child(cs)
		w.add_child(block)
	else:
		box(w, Vector3(0, H / 2, 0), Vector3(S, H, 0.25), mt, true)
	if not door:
		box(w, Vector3(0, 0.55, 0), Vector3(S, 0.06, 0.34), "wood")

func _house():
	var L := N * S
	box(self, Vector3(0, -0.15, 0), Vector3(L, 0.3, L), "floor", true)
	box(self, Vector3(0, H + 0.15, 0), Vector3(L, 0.3, L), "ceil", true)
	box(self, Vector3(0, -0.4, 0), Vector3(200, 0.2, 200), "wall2", true)
	box(self, Vector3(0, H + 3.2, 0), Vector3(L + 0.4, 5.6, L + 0.4), "wall2") # étage
	for k in 18:
		box(self, Vector3(-L / 2 + 1.5 + k * 3.0, H + 2.5, L / 2 + 0.22), Vector3(1.1, 1.8, 0.05), "black")
	for x in N:
		for y in N:
			var c := Vector2i(x, y)
			var p := pos_of(c)
			var mt := "wall" if (x / 3 + y / 3) % 2 == 0 else "wall2"
			if y == 0:
				wall(p + Vector3(0, 0, -S / 2), true, false, x % 2 == 0, mt)
			if x == 0:
				wall(p + Vector3(-S / 2, 0, 0), false, false, y % 2 == 0, mt)
			if x < N - 1:
				wall(p + Vector3(S / 2, 0, 0), false, links[c].has(c + Vector2i.RIGHT), false, mt)
			else:
				wall(p + Vector3(S / 2, 0, 0), false, false, y % 2 == 0, mt)
			if y < N - 1:
				wall(p + Vector3(0, 0, S / 2), true, links[c].has(c + Vector2i.DOWN), false, mt)
			else:
				wall(p + Vector3(0, 0, S / 2), true, c == exit_cell, x % 2 == 0 and c != exit_cell, mt)
			_furnish(c, p)
			var l := OmniLight3D.new()
			l.position = p + Vector3(0, 2.7, 0)
			l.light_color = Color(1.0, 0.65, 0.35)
			l.omni_range = 5.5
			l.light_energy = 0.5 if rng.randf() < 0.3 else 0.0
			l.distance_fade_enabled = true
			l.distance_fade_begin = 25
			add_child(l)
			lamps.append(l)
			cyl(self, p + Vector3(0, 3.1, 0), 0.02, 0.6, "metal")
			cyl(self, p + Vector3(0, 2.75, 0), 0.28, 0.2, "sheet", Vector3.ZERO, 0.1)

# ---------- meubles (dans les coins, portes toujours libres) ----------
func _furnish(c: Vector2i, p: Vector3):
	if c == morgue:
		_morgue(p)
		return
	var kinds := ["bed", "shelf", "table", "sofa", "wardrobe", "piano", "bath", "clock"]
	var type: int = (c.x * 3 + c.y * 5) % kinds.size()
	var i := 0
	for corner in [Vector3(-1.9, 0, -1.9), Vector3(1.9, 0, -1.9), Vector3(-1.9, 0, 1.9), Vector3(1.9, 0, 1.9)]:
		var f := Node3D.new()
		f.position = p + corner
		f.rotation.y = (0.0 if corner.z < 0 else PI) + rng.randf_range(-0.05, 0.05)
		add_child(f)
		furniture(f, kinds[(type + [0, 4, 2, 1][i]) % kinds.size()])
		i += 1
	box(self, p + Vector3(0, 0.005, 0), Vector3(2.6, 0.01, 3.4), "cloth")
	var frame := box(self, p + Vector3(-1.9, 1.9, -2.82), Vector3(0.8, 1.0, 0.05), "metal")
	box(frame, Vector3(0, 0, 0.03), Vector3(0.66, 0.86, 0.01), "black")

func furniture(f: Node3D, kind: String):
	var solid := func(pos: Vector3, size: Vector3, m: String): box(f, pos, size, m, true)
	var legs := func(w: float, d: float, h: float):
		for x in [-w, w]:
			for z in [-d, d]:
				cyl(f, Vector3(x, h / 2, z), 0.035, h, "wood", Vector3.ZERO, 0.06)
	match kind:
		"bed":
			solid.call(Vector3(0, 0.35, 0), Vector3(1.2, 0.3, 1.9), "wood")
			box(f, Vector3(0, 0.6, 0.05), Vector3(1.1, 0.22, 1.75), "sheet")
			box(f, Vector3(0, 0.73, 0.4), Vector3(1.15, 0.08, 1.0), "cloth")
			ball(f, Vector3(0, 0.77, -0.6), 0.25, "sheet", Vector3(1.6, 0.4, 0.8))
			box(f, Vector3(0, 0.8, -0.95), Vector3(1.3, 1.1, 0.1), "wood")
			legs.call(0.55, 0.9, 0.3)
		"shelf":
			solid.call(Vector3(0, 1.2, -0.5), Vector3(1.6, 2.4, 0.1), "wood")
			for s in [-0.8, 0.8]:
				box(f, Vector3(s, 1.2, -0.3), Vector3(0.08, 2.4, 0.45), "wood")
			for r in 5:
				box(f, Vector3(0, 0.15 + r * 0.55, -0.3), Vector3(1.6, 0.05, 0.45), "wood")
				var x := -0.72
				while r < 4 and x < 0.7:
					var w := rng.randf_range(0.04, 0.1)
					var h := rng.randf_range(0.25, 0.45)
					box(f, Vector3(x + w / 2, 0.18 + r * 0.55 + h / 2, -0.28), Vector3(w * 0.9, h, 0.3), ["cloth", "wall2", "sheet", "black"][rng.randi() % 4])
					x += w
		"table":
			solid.call(Vector3(0, 0.78, 0), Vector3(1.5, 0.07, 1.0), "wood")
			legs.call(0.65, 0.4, 0.76)
			for s in [-0.3, 0.3]:
				cyl(f, Vector3(s, 0.83, 0.1), 0.16, 0.02, "white")
				cyl(f, Vector3(s, 0.93, -0.25), 0.015, 0.22, "sheet")
			box(f, Vector3(0, 0.5, 0.75), Vector3(0.5, 0.06, 0.45), "cloth")
			box(f, Vector3(0, 0.9, 0.97), Vector3(0.5, 0.75, 0.05), "wood")
		"sofa":
			solid.call(Vector3(0, 0.3, 0), Vector3(1.7, 0.35, 0.8), "cloth")
			cap(f, Vector3(-0.75, 0.8, -0.35), Vector3(0.75, 0.8, -0.35), 0.22, "cloth")
			for s in [-0.85, 0.85]:
				cap(f, Vector3(s, 0.62, -0.25), Vector3(s, 0.62, 0.3), 0.15, "cloth")
			for s in [-0.38, 0.38]:
				ball(f, Vector3(s, 0.5, 0.05), 0.38, "cloth", Vector3(1, 0.3, 0.9))
			legs.call(0.75, 0.3, 0.14)
		"wardrobe":
			solid.call(Vector3(0, 1.15, -0.2), Vector3(1.4, 2.2, 0.65), "wood")
			box(f, Vector3(0, 2.3, -0.2), Vector3(1.55, 0.12, 0.75), "wood")
			for s in [-0.34, 0.34]:
				box(f, Vector3(s, 1.15, 0.14), Vector3(0.6, 1.95, 0.03), "wood")
				ball(f, Vector3(s * 0.25, 1.1, 0.19), 0.035, "metal")
		"piano":
			solid.call(Vector3(0, 0.7, -0.2), Vector3(1.5, 1.3, 0.55), "black")
			box(f, Vector3(0, 0.78, 0.17), Vector3(1.4, 0.06, 0.25), "white")
			for k in 20:
				box(f, Vector3(-0.66 + k * 0.069, 0.82, 0.12), Vector3(0.03, 0.03, 0.14), "black")
		"bath":
			solid.call(Vector3(0, 0.35, 0), Vector3(0.9, 0.5, 1.6), "white")
			box(f, Vector3(0, 0.605, 0), Vector3(0.72, 0.01, 1.4), "black")
			cyl(f, Vector3(0, 0.85, -0.72), 0.03, 0.5, "metal")
			legs.call(0.35, 0.65, 0.12)
		"clock":
			solid.call(Vector3(0, 1.1, -0.4), Vector3(0.55, 2.2, 0.35), "wood")
			cyl(f, Vector3(0, 1.85, -0.21), 0.2, 0.03, "sheet", Vector3(PI / 2, 0, 0))
			box(f, Vector3(0, 1.9, -0.19), Vector3(0.015, 0.14, 0.01), "black")
			cyl(f, Vector3(0, 0.9, -0.21), 0.1, 0.02, "metal", Vector3(PI / 2, 0, 0))

var gore: Node3D
func _morgue(p: Vector3):
	gore = Node3D.new()
	gore.position = p
	add_child(gore)
	for i in 4:
		var b := Node3D.new()
		b.position = Vector3(-1.8 if i % 2 == 0 else 1.8, 0, -1.6 if i < 2 else 1.6)
		b.rotation.y = rng.randf_range(-0.5, 0.5)
		gore.add_child(b)
		box(b, Vector3(0, 0.01, 0), Vector3(1.3, 0.01, 1.9), "blood")
		cap(b, Vector3(0, 0.18, -0.35), Vector3(0, 0.16, 0.2), 0.18, "dead")
		ball(b, Vector3(0.05, 0.14, -0.72), 0.13, "dead")
		for s in [-1, 1]:
			cap(b, Vector3(s * 0.2, 0.12, -0.35), Vector3(s * 0.55, 0.07, 0.1), 0.06, "dead")
			cap(b, Vector3(s * 0.1, 0.12, 0.3), Vector3(s * 0.28, 0.08, 1.05), 0.09, "dead")
		for k in 14:
			ball(b, Vector3(rng.randf_range(-0.2, 0.2), 0.3, rng.randf_range(-0.1, 0.25)), rng.randf_range(0.03, 0.08), "organ", Vector3(1.4, 0.6, 1))
	var red := OmniLight3D.new()
	red.position = Vector3(0, 2.4, 0)
	red.light_color = Color(0.9, 0.2, 0.15)
	red.omni_range = 5
	gore.add_child(red)

func apply_blur():
	if not blur:
		return
	var sh := Shader.new()
	sh.code = "shader_type spatial; render_mode unshaded, cull_disabled; uniform sampler2D s: hint_screen_texture, filter_nearest; void fragment(){ vec2 g = vec2(48.0, 27.0); ALBEDO = textureLod(s, (floor(SCREEN_UV*g)+0.5)/g, 0.0).rgb; }"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	for o in get_children():
		if o.has_meta("type") and o.get_meta("type") == "stain":
			box(o, Vector3(0, 0.03, 0), Vector3(1.0, 0.06, 0.8), "black").material_override = sm
	for body in gore.get_children():
		if body is Node3D and not body is Light3D:
			var i := box(body, Vector3(0, 0.3, 0.1), Vector3(1.4, 0.6, 2.1), "black")
			i.material_override = sm

# ---------- environnement ----------
func _environment():
	env = Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.08, 0.09, 0.13)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.ssao_enabled = true
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.035
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.75
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24, 40, 0)
	sun.light_color = Color(1.0, 0.72, 0.45)
	sun.light_energy = 1.8
	sun.shadow_enabled = true
	sun.light_volumetric_fog_energy = 4.0
	add_child(sun)

func set_rt(on: bool):
	rt = on
	env.sdfgi_enabled = on
	env.ssr_enabled = on
	env.ssil_enabled = on
	sun.light_angular_distance = 0.8 if on else 0.0

# ---------- joueur ----------
func _player():
	player = CharacterBody3D.new()
	var c := CollisionShape3D.new()
	var s := CapsuleShape3D.new()
	s.radius = 0.3
	s.height = 1.7
	c.shape = s
	c.position.y = 0.85
	player.add_child(c)
	cam = Camera3D.new()
	cam.position.y = 1.62
	cam.fov = 75
	cam.near = 0.03
	player.add_child(cam)
	add_child(player)
	player.position = pos_of(start)
	torch = SpotLight3D.new()
	torch.position = Vector3(0.2, -0.15, 0)
	torch.spot_range = 16
	torch.spot_angle = 30
	torch.light_energy = 3.5
	torch.shadow_enabled = true
	cam.add_child(torch)
	hands = Node3D.new()
	cam.add_child(hands)
	if ResourceLoader.exists("res://models/hands.glb"):
		hands.add_child(load("res://models/hands.glb").instantiate())
		return
	for side in [-1, 1]:
		var h := Node3D.new()
		h.position = Vector3(side * 0.27, -0.27, -0.48)
		h.rotation = Vector3(0.15, side * 0.18, side * -0.35)
		hands.add_child(h)
		cap(h, Vector3(side * 0.09, -0.12, 0.3), Vector3(0, 0, 0.07), 0.048, "cloth")
		ball(h, Vector3.ZERO, 0.052, "skin", Vector3(0.95, 0.5, 1.15))
		for f in 4:
			var x := (f - 1.5) * 0.024
			var ln: float = [0.035, 0.044, 0.047, 0.038][f if side > 0 else 3 - f]
			var k := Vector3(x, 0.002, -0.05)
			var m := k + Vector3(x * 0.15, -0.006, -ln)
			cap(h, k, m, 0.0115, "skin")
			cap(h, m, m + Vector3(0, -0.022, -ln * 0.6), 0.0105, "skin")
			ball(h, m + Vector3(0, -0.013, -ln * 0.64), 0.007, "sheet", Vector3(1, 0.5, 1.5))
		cap(h, Vector3(-side * 0.04, 0, 0.01), Vector3(-side * 0.07, -0.015, -0.055), 0.015, "skin")
	cyl(hands, Vector3(0.27, -0.27, -0.55), 0.028, 0.2, "black", Vector3(PI / 2, 0, 0))

# ---------- objets ----------
func item(c: Vector2i, offset: Vector3, type: String, size: Vector3, m: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.position = pos_of(c) + offset
	b.set_meta("type", type)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size.max(Vector3.ONE * 0.4)
	cs.shape = sh
	b.add_child(cs)
	box(b, Vector3.ZERO, size, m)
	add_child(b)
	return b

func _items():
	for c in [Vector2i(4, 6), Vector2i(4, 4), Vector2i(4, 3)]:
		item(c, Vector3(0, 0.02, 0.5), "stain", Vector3(0.9, 0.02, 0.7), "blood")
	for c in [Vector2i(0, 1), Vector2i(8, 2), Vector2i(1, 8)]:
		var f := item(c, Vector3(0, 0.15, 0), "fuse", Vector3(0.09, 0.22, 0.09), "metal")
		var glow := OmniLight3D.new()
		glow.light_color = Color(0.4, 0.8, 1.0)
		glow.light_energy = 0.4
		glow.omni_range = 1.5
		f.add_child(glow)
	item(Vector2i(8, 8), Vector3(1.15, 1.4, -2.8), "panel", Vector3(0.4, 0.7, 0.2), "metal")
	item(morgue, Vector3(0, 0.05, 0), "key", Vector3(0.18, 0.04, 0.07), "metal")
	item(exit_cell, Vector3(0, 1.25, S / 2), "exit", Vector3(1.75, 2.5, 0.15), "wood")

# ---------- entités ----------
func spawn_ghosts():
	for c in [Vector2i(1, 0), Vector2i(7, 1), Vector2i(7, 7)]:
		var g := Node3D.new()
		cap(g, Vector3(0, 0.9, 0), Vector3(0, 1.9, -0.15), 0.16, "black")
		ball(g, Vector3(0.07, 2.22, -0.25), 0.15, "dead", Vector3(0.8, 1.4, 0.9))
		ball(g, Vector3(0.07, 2.15, -0.38), 0.05, "black", Vector3(1, 2.2, 0.5))
		for s in [-1, 1]:
			cap(g, Vector3(s * 0.18, 1.8, -0.1), Vector3(s * 0.55, 1.1, -0.2), 0.045, "black")
			cap(g, Vector3(s * 0.55, 1.1, -0.2), Vector3(s * 0.45, 0.35, -0.55), 0.03, "dead")
			cap(g, Vector3(s * 0.1, 0.9, 0), Vector3(s * 0.2, 0.05, 0.1), 0.055, "black")
		g.position = pos_of(c)
		add_child(g)
		play("monstre", g)
		ghosts.append({"n": g, "home": c, "next": c, "prev": c})

func path_step(from: Vector2i, to: Vector2i) -> Vector2i:
	var came := {to: to}
	var q: Array[Vector2i] = [to]
	while q:
		var c: Vector2i = q.pop_front()
		if c == from:
			return came[c]
		for n in links[c]:
			if not came.has(n):
				came[n] = c
				q.append(n)
	return from

func _ghost_move(delta: float):
	var pc := cell_of(player.position)
	for gh in ghosts:
		var g: Node3D = gh.n
		var here := cell_of(g.position)
		var d := g.position.distance_to(player.position)
		var chase := d < 14.0
		var target: Vector3 = pos_of(gh.next)
		if chase and here == pc:
			target = player.position
		elif g.position.distance_to(target) < 0.2:
			if chase:
				gh.next = path_step(here, pc)
			else:
				var opt: Array = links[here].filter(func(n): return n != gh.prev)
				gh.next = opt.pick_random() if opt else links[here][0]
			gh.prev = here
		target.y = 0
		g.position = g.position.move_toward(target, delta * (2.7 if chase else 1.3))
		var look := Vector3(target.x, 0, target.z)
		if look.distance_to(g.position) > 0.1:
			g.look_at(look)
		g.rotation.z = sin(time * 17.0) * 0.04
		if d < 1.1:
			caught()
			return

func caught():
	play("cri")
	player.position = pos_of(start)
	for gh in ghosts:
		gh.n.position = pos_of(gh.home)
		gh.next = gh.home
	fade.color = Color(0.3, 0, 0, 1)
	create_tween().tween_property(fade, "color:a", 0.0, 2.5)
	info.text = "Ils t'ont attrapé…"

# ---------- audio ----------
func _audio():
	for n in SOUNDS:
		for ext in ["ogg", "mp3", "wav"]:
			var path := "res://audio/%s.%s" % [n, ext]
			if ResourceLoader.exists(path):
				sfx[n] = load(path)
				break
		if not sfx.has(n):
			sfx[n] = synth(n)

# sons de secours générés par code, remplacés par les fichiers de audio/
func synth(n: String) -> AudioStreamWAV:
	var rate := 22050
	var dur: float = {"ambiance": 8.0, "monstre": 4.0, "chuchotement": 3.0, "stay_with_us": 4.0, "cri": 1.5}.get(n, 0.25)
	var data := PackedByteArray()
	data.resize(int(rate * dur) * 2)
	var low := 0.0
	for i in data.size() / 2:
		var t := float(i) / rate
		var w := randf_range(-1, 1)
		low = lerpf(low, w, 0.03)
		var v := low * 0.8 * exp(-t * 18.0)
		match n:
			"ambiance": v = sin(TAU * 43 * t) * 0.12 + sin(TAU * 45.5 * t) * 0.1 + low * 0.25
			"monstre": v = (sin(TAU * 61 * t + sin(t * 23) * 3) * 0.3 + low) * absf(sin(t * PI / 2))
			"chuchotement", "stay_with_us": v = (w - low) * 0.18 * maxf(0, sin(t * 7.0)) * sin(t * PI / dur)
			"cri": v = (sin(TAU * (700 + 300 * sin(t * 40)) * t) * 0.4 + w * 0.5) * (1.0 - t / dur)
		data.encode_s16(i * 2, int(clampf(v, -1, 1) * 32000))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.data = data
	return s

func play(n: String, at: Node3D = null):
	var p: Node = AudioStreamPlayer3D.new() if at else AudioStreamPlayer.new()
	p.stream = sfx[n]
	(at if at else self).add_child(p)
	if n in ["ambiance", "monstre"]:
		p.finished.connect(p.play)
	else:
		p.finished.connect(p.queue_free)
	p.play()

# ---------- interface ----------
func label(parent: Control, text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l

func full(c: Control) -> Control:
	ui.add_child(c)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func button(p: Control, text: String, cb: Callable):
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	p.add_child(b)

func check(p: Control, text: String, on: bool, cb: Callable):
	var b := CheckButton.new()
	b.text = text
	b.button_pressed = on
	b.toggled.connect(cb)
	p.add_child(b)

func _ui():
	ui = CanvasLayer.new()
	add_child(ui)
	fade = full(ColorRect.new())
	fade.color = Color(0, 0, 0, 0)
	var hud: Control = full(VBoxContainer.new())
	goal = label(hud, "", 22)
	info = label(hud, "", 26)
	var dot: Control = full(CenterContainer.new())
	label(dot, "·", 30)
	menu = full(CenterContainer.new())
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel := PanelContainer.new()
	menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	label(v, "STAY WITH US", 64)
	label(v, "Avertissement : ce jeu montre du sang, des organes et des cadavres réalistes.", 18)
	check(v, "Flouter le sang et les organes", blur, func(x): blur = x)
	check(v, "Ray tracing (éclairage global, reflets)", rt, set_rt)
	button(v, "Jouer / Reprendre", begin)
	button(v, "Quitter", func(): get_tree().quit())
	label(v, "ZQSD/WASD : bouger · Maj : courir · E : agir · F : lampe · Échap : menu", 16)

var started := false
func begin():
	menu.hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	playing = true
	if not started:
		started = true
		apply_blur()
		play("ambiance")
		info.text = "On t'a engagé pour nettoyer la villa. Trois taches t'attendent."
		update_goal()

func update_goal():
	if stains < 3: goal.text = "Nettoie les taches dans le grand couloir (%d/3)" % stains
	elif not has_key: goal.text = "Trouve la salle au bout du couloir nord"
	elif not power: goal.text = "Trouve 3 fusibles (%d/3) puis le tableau électrique (angle sud-est)" % fuses
	else: goal.text = "Retourne à la porte d'entrée, au sud. FUIS."

func interact():
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_basis.z * 2.6, 1, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit or not hit.collider.has_meta("type"):
		return
	var o: Node = hit.collider
	match o.get_meta("type"):
		"stain":
			stains += 1
			play("nettoyage")
			o.queue_free()
			info.text = "…ce n'est pas de la peinture." if stains < 3 else "Une odeur vient du nord."
		"key":
			if stains < 3:
				info.text = "Finis d'abord le ménage."
				return
			has_key = true
			o.queue_free()
			play("chuchotement")
			play("porte")
			info.text = "La clé de l'entrée. Le courant saute. Quelque chose bouge."
			for l in lamps:
				l.light_energy = 0.0
			spawn_ghosts()
		"fuse":
			fuses += 1
			play("interrupteur")
			o.queue_free()
		"panel":
			if fuses < 3 or not has_key:
				info.text = "Il manque des fusibles." if has_key else "Le tableau est mort."
				return
			power = true
			play("interrupteur")
			for l in lamps:
				l.light_energy = 0.35 if rng.randf() < 0.5 else 0.0
			info.text = "La serrure électrique de l'entrée est alimentée."
		"exit":
			if not power:
				info.text = "Verrouillée. Il faut la clé ET le courant."
				return
			escape(o)
	update_goal()

func escape(door: Node):
	ended = true
	play("porte")
	door.queue_free()
	for gh in ghosts:
		gh.n.queue_free()
	ghosts.clear()
	info.text = ""
	goal.text = ""
	sun.rotation_degrees = Vector3(-20, 190, 0)
	var out := pos_of(exit_cell) + Vector3(0, 0, S / 2 + 1)
	var t := create_tween()
	t.tween_property(player, "position", out + Vector3(0, 0, 9), 5.0)
	t.tween_property(player, "rotation:y", 0.0, 0.1)
	t.tween_property(cam, "rotation:x", 0.15, 1.0)
	t.tween_callback(func(): play("chuchotement"); play("stay_with_us"); info.text = "stay with us…")
	t.tween_interval(3.0)
	t.tween_callback(func(): play("stay_with_us"); info.text = "stay with us… stay with us…")
	t.tween_interval(4.0)
	t.tween_property(fade, "color", Color.BLACK, 4.0)
	t.tween_callback(func(): info.text = "STAY WITH US — Fin"; Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	player.rotation.y = PI

# ---------- boucle ----------
func _unhandled_input(e):
	if e is InputEventMouseMotion and playing and not ended:
		player.rotate_y(-e.relative.x * 0.0025)
		pitch = clampf(pitch - e.relative.y * 0.0025, -1.4, 1.4)
		cam.rotation.x = pitch
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE:
			if ended:
				get_tree().quit()
			playing = false
			menu.show()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif playing and not ended:
			if e.physical_keycode == KEY_E: interact()
			if e.physical_keycode == KEY_F: torch.visible = not torch.visible

func _physics_process(delta):
	if not playing or ended:
		return
	time += delta
	var i := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))).normalized()
	var run := Input.is_physical_key_pressed(KEY_SHIFT)
	var dir := player.basis * Vector3(i.x, 0, i.y)
	player.velocity = dir * (4.2 if run else 2.4)
	player.move_and_slide()
	player.position.y = 0
	if i != Vector2.ZERO:
		step_t += delta * (1.6 if run else 1.0)
		if step_t > 0.55:
			step_t = 0
			play("pas")
	var bob := sin(time * (11.0 if run else 7.0)) * (0.025 if i != Vector2.ZERO else 0.004)
	cam.position.y = 1.62 + bob
	hands.position.y = -bob * 0.6
	_ghost_move(delta)
	if ghosts and fmod(time, 1.0) < delta:
		for gh in ghosts:
			if gh.n.position.distance_to(player.position) < 10:
				play("coeur")
				break
