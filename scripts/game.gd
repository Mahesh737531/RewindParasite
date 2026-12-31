extends Node2D
## Rewind Parasite — prototype v2
## Fixed 60 Hz simulation. Every host owns its own history buffer.
## Possess, rewind, paradox, residue. Three data-driven rooms.

const VIEW := Vector2(1280.0, 720.0)
const HISTORY_MAX := 300          # 5 s at 60 Hz
const REWIND_RATE := 3.0          # seconds of history rewound per second held
const EXPOSED_LIMIT := 3.0        # seconds the parasite survives outside a host
const PARASITE_SPEED := 240.0
const POSSESS_RANGE := 120.0
const PARADOX_DIST := 32.0
const HOST_RADIUS := 18.0
const PARASITE_RADIUS := 8.0
const ARROW_SPEED := 440.0
const ARROW_LIFE := 3.0
const GUARD_RANGE := 48.0
const ARCHER_RANGE := 540.0
const GUARD_SIGHT := 460.0

const C_BG := Color(0.04, 0.05, 0.07)
const C_FLOOR := Color(0.07, 0.08, 0.11)
const C_WALL := Color(0.17, 0.19, 0.25)
const C_WALL_EDGE := Color(0.27, 0.31, 0.4)
const C_CYAN := Color(0.42, 0.9, 1.0)
const C_GUARD := Color(0.98, 0.62, 0.22)
const C_ARCHER := Color(0.35, 0.85, 0.55)
const C_EXIT := Color(0.35, 0.95, 0.55)


class Host:
	var id: String = ""
	var kind: String = "guard"
	var pos: Vector2 = Vector2.ZERO
	var hp: int = 3
	var max_hp: int = 3
	var alive: bool = true
	var possessed: bool = false
	var energy: float = 0.0
	var max_energy: float = 2.0
	var speed: float = 110.0
	var history: Array = []
	var memory: Vector2 = Vector2.ZERO
	var attack_cd: float = 0.0
	var fire_cd: float = 0.0
	var facing: Vector2 = Vector2.RIGHT
	var home: Vector2 = Vector2.ZERO
	var patrol_t: float = 0.0


var levels: Array = []
var level_index := 0
var level_name := ""

var walls: Array = []
var door: Rect2 = Rect2()
var door_open := false
var exit_zone: Rect2 = Rect2()
var hosts: Array = []
var arrows: Array = []
var particles: Array = []
var parasite_pos := Vector2.ZERO
var parasite_in: Host = null
var exposed := 0.0
var possessed: Host = null
var rewind_held := false
var joystick_active := false
var joystick_origin := Vector2.ZERO
var joystick_dir := Vector2.ZERO
var status := "playing"          # playing | won | dead | all_clear
var message := ""
var win_timer := 0.0
var banner := 0.0
var shake := 0.0
var rewind_glow := 0.0
var time_alive := 0.0

var font: Font
var rng := RandomNumberGenerator.new()
var ui_layer: CanvasLayer
var possess_btn: Button
var rewind_btn: Button
var restart_btn: Button


func _ready() -> void:
	font = ThemeDB.fallback_font
	rng.seed = 1234567
	_build_ui()
	_load_levels()
	_start_level(0)


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	possess_btn = _make_button("POSSESS", Vector2(1030.0, 560.0), Vector2(220.0, 136.0), Color(0.12, 0.42, 0.5), Color(0.2, 0.6, 0.7))
	possess_btn.pressed.connect(_try_possess)
	ui_layer.add_child(possess_btn)

	rewind_btn = _make_button("REWIND", Vector2(790.0, 560.0), Vector2(220.0, 136.0), Color(0.2, 0.25, 0.45), Color(0.32, 0.4, 0.68))
	rewind_btn.button_down.connect(_on_rewind_down)
	rewind_btn.button_up.connect(_on_rewind_up)
	ui_layer.add_child(rewind_btn)

	restart_btn = _make_button("RESTART", Vector2(1110.0, 18.0), Vector2(150.0, 46.0), Color(0.18, 0.19, 0.24), Color(0.3, 0.32, 0.4))
	restart_btn.add_theme_font_size_override("font_size", 18)
	restart_btn.pressed.connect(_restart)
	ui_layer.add_child(restart_btn)


func _make_button(text: String, pos: Vector2, size: Vector2, col: Color, col_hover: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	var normal := StyleBoxFlat.new()
	normal.bg_color = col
	normal.set_corner_radius_all(20)
	normal.set_border_width_all(2)
	normal.border_color = Color(col_hover.r, col_hover.g, col_hover.b, 0.55)
	normal.content_margin_left = 8.0
	normal.content_margin_right = 8.0
	var pressed := normal.duplicate()
	pressed.bg_color = col_hover
	var hover := normal.duplicate()
	hover.bg_color = col.lightened(0.12)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _on_rewind_down() -> void:
	rewind_held = true


func _on_rewind_up() -> void:
	rewind_held = false


func _load_levels() -> void:
	levels.clear()
	var f := FileAccess.open("res://data/levels.json", FileAccess.READ)
	if f == null:
		push_error("levels.json missing")
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("levels.json invalid")
		return
	for lv in data.get("levels", []):
		levels.append(lv)


func _start_level(index: int) -> void:
	level_index = index
	walls.clear()
	hosts.clear()
	arrows.clear()
	particles.clear()
	door_open = false
	status = "playing"
	message = ""
	exposed = 0.0
	parasite_in = null
	possessed = null
	win_timer = 0.0
	banner = 2.2
	shake = 0.0
	rewind_glow = 0.0
	time_alive = 0.0

	if index < 0 or index >= levels.size():
		return
	var data: Dictionary = levels[index]
	level_name = str(data.get("name", "Room %d" % (index + 1)))

	for w in data.get("walls", []):
		walls.append(Rect2(float(w[0]), float(w[1]), float(w[2]), float(w[3])))
	var d = data.get("door", [0, 0, 0, 0])
	door = Rect2(float(d[0]), float(d[1]), float(d[2]), float(d[3]))
	var e = data.get("exit", [0, 0, 0, 0])
	exit_zone = Rect2(float(e[0]), float(e[1]), float(e[2]), float(e[3]))

	var p = data.get("parasite", [200, 600])
	parasite_pos = Vector2(float(p[0]), float(p[1]))

	for hd in data.get("hosts", []):
		var h := Host.new()
		h.id = str(hd.get("id", "host"))
		h.kind = str(hd.get("kind", "guard"))
		var hp_pos = hd.get("pos", [0, 0])
		h.pos = Vector2(float(hp_pos[0]), float(hp_pos[1]))
		h.home = h.pos
		h.max_hp = int(hd.get("hp", 3))
		h.hp = h.max_hp
		h.max_energy = float(hd.get("energy", 2.0))
		h.energy = h.max_energy
		h.speed = float(hd.get("speed", 110.0))
		h.memory = h.pos
		hosts.append(h)

	queue_redraw()


func _restart() -> void:
	_start_level(level_index)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			joystick_active = true
			joystick_origin = event.position
			joystick_dir = Vector2.ZERO
		else:
			joystick_active = false
			joystick_dir = Vector2.ZERO
	elif event is InputEventScreenDrag:
		if joystick_active:
			var d: Vector2 = event.position - joystick_origin
			joystick_dir = d.limit_length(80.0) / 80.0
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			_try_possess()
		elif event.keycode == KEY_ENTER or event.keycode == KEY_BACKSPACE:
			_restart()


func _get_move_input() -> Vector2:
	if joystick_active and joystick_dir.length() > 0.15:
		return joystick_dir.limit_length(1.0)
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1.0
	if v.length() > 0.0:
		return v.normalized()
	return Vector2.ZERO


func _collides(pos: Vector2, radius: float) -> bool:
	for w in walls:
		if (w as Rect2).grow(radius).has_point(pos):
			return true
	if not door_open and door.grow(radius).has_point(pos):
		return true
	return false


func _move_circle(pos: Vector2, delta_pos: Vector2, radius: float) -> Vector2:
	var np := pos + Vector2(delta_pos.x, 0.0)
	if _collides(np, radius):
		np = pos
	np += Vector2(0.0, delta_pos.y)
	if _collides(np, radius):
		np = Vector2(np.x, pos.y)
	return np


func _record(h: Host) -> void:
	h.history.append({"pos": h.pos, "hp": h.hp})
	if h.history.size() > HISTORY_MAX:
		h.history.pop_front()


func _physics_process(delta: float) -> void:
	time_alive += delta
	banner = max(banner - delta, 0.0)
	shake = max(shake - delta * 2.5, 0.0)
	rewind_glow = max(rewind_glow - delta * 2.0, 0.0)
	_update_particles(delta)

	if status == "won":
		win_timer -= delta
		if win_timer <= 0.0:
			if level_index + 1 < levels.size():
				_start_level(level_index + 1)
			else:
				status = "all_clear"
		queue_redraw()
		return
	if status != "playing":
		queue_redraw()
		return

	_update_parasite(delta)
	_update_hosts(delta)
	_update_arrows(delta)
	_check_win()
	queue_redraw()


func _update_parasite(delta: float) -> void:
	if parasite_in == null:
		var dir := _get_move_input()
		parasite_pos = _move_circle(parasite_pos, dir * PARASITE_SPEED * delta, PARASITE_RADIUS)
		exposed += delta
		if exposed >= EXPOSED_LIMIT:
			_die("The parasite dried out — 3 seconds outside a host")
	else:
		parasite_pos = possessed.pos
		exposed = 0.0


func _update_hosts(delta: float) -> void:
	for h in hosts:
		if not h.alive:
			continue
		if h.possessed:
			_update_possessed_host(h, delta)
		else:
			_update_ai_host(h, delta)


func _update_possessed_host(h: Host, delta: float) -> void:
	var rewinding := rewind_held or Input.is_key_pressed(KEY_R)
	if rewinding and h.energy > 0.0 and h.history.size() > 1:
		h.energy = max(h.energy - delta, 0.0)
		rewind_glow = 1.0
		var steps: int = int(round(REWIND_RATE * 60.0 * delta))
		if steps < 1:
			steps = 1
		for i in steps:
			if h.history.size() > 1:
				var snap: Dictionary = h.history.pop_back()
				h.pos = snap["pos"]
				h.hp = int(snap["hp"])
		_check_paradox(h)
		return

	var dir := _get_move_input()
	if dir.length() > 0.0:
		h.facing = dir
		h.pos = _move_circle(h.pos, dir * h.speed * delta, HOST_RADIUS)
	_record(h)

	if h.kind == "guard" and h.pos.distance_to(door.get_center()) < 84.0:
		if not door_open:
			door_open = true
			_spawn_burst(door.get_center(), C_EXIT, 18, 220.0)
			shake = 0.4


func _update_ai_host(h: Host, delta: float) -> void:
	var target := parasite_pos if parasite_in == null else possessed.pos
	var to_target := target - h.pos
	var dist := to_target.length()
	var dir := Vector2.ZERO

	if h.kind == "guard":
		if dist < GUARD_SIGHT:
			h.memory = target
			if dist > 1.0:
				dir = to_target / dist
		else:
			# patrol around home until it sees the parasite again
			h.patrol_t += delta
			var offset := Vector2(sin(h.patrol_t * 0.7), cos(h.patrol_t * 0.9)) * 90.0
			var goal := h.home + offset
			var d2 := goal - h.pos
			if d2.length() > 6.0:
				dir = d2.normalized()
	elif h.kind == "archer":
		h.memory = target
		if dist < 250.0 and dist > 1.0:
			dir = -to_target / dist
		elif dist > 420.0 and dist > 1.0:
			dir = to_target / dist
		elif dist > 1.0:
			dir = Vector2(-to_target.y, to_target.x).normalized() * 0.6

	if dir.length() > 0.0:
		h.facing = dir.normalized()
		h.pos = _move_circle(h.pos, dir * h.speed * delta, HOST_RADIUS)
	_record(h)

	if h.kind == "guard":
		h.attack_cd = max(h.attack_cd - delta, 0.0)
		if h.attack_cd <= 0.0 and h.pos.distance_to(target) < GUARD_RANGE:
			h.attack_cd = 1.0
			_guard_hit(h)
	elif h.kind == "archer":
		h.fire_cd = max(h.fire_cd - delta, 0.0)
		if h.fire_cd <= 0.0 and dist < ARCHER_RANGE:
			h.fire_cd = 1.5
			_fire_arrow(h, target)


func _guard_hit(h: Host) -> void:
	_spawn_burst(h.pos + h.facing * 30.0, C_GUARD, 8, 160.0)
	if parasite_in == null:
		if parasite_pos.distance_to(h.pos) < GUARD_RANGE:
			_die("A Guard caught the parasite outside a host")
		return
	if possessed != null and possessed.pos.distance_to(h.pos) < GUARD_RANGE:
		possessed.hp -= 1
		shake = 0.6
		if possessed.hp <= 0:
			_kill_host(possessed)


func _fire_arrow(h: Host, target: Vector2) -> void:
	var dir := target - h.pos
	if dir.length() < 1.0:
		return
	dir = dir.normalized()
	arrows.append({
		"pos": h.pos + dir * 24.0,
		"vel": dir * ARROW_SPEED,
		"life": ARROW_LIFE,
	})


func _update_arrows(delta: float) -> void:
	var keep: Array = []
	for a in arrows:
		var pos: Vector2 = a["pos"] + a["vel"] * delta
		a["pos"] = pos
		a["life"] = float(a["life"]) - delta
		if float(a["life"]) <= 0.0:
			continue
		if _collides(pos, 4.0):
			_spawn_burst(pos, Color(1.0, 0.85, 0.4), 5, 90.0)
			continue
		if parasite_in == null and pos.distance_to(parasite_pos) < 14.0:
			_die("An Archer's arrow hit the parasite")
			return
		if possessed != null and pos.distance_to(possessed.pos) < HOST_RADIUS:
			possessed.hp -= 1
			shake = 0.5
			_spawn_burst(pos, C_CYAN, 8, 150.0)
			if possessed.hp <= 0:
				_kill_host(possessed)
			continue
		keep.append(a)
	arrows = keep


func _try_possess() -> void:
	if status != "playing":
		return
	var origin := parasite_pos if parasite_in == null else possessed.pos
	var best: Host = null
	var best_d := POSSESS_RANGE
	for h in hosts:
		if not h.alive or h.possessed:
			continue
		var d := origin.distance_to(h.pos)
		if d <= best_d:
			best_d = d
			best = h
	if best == null:
		return
	if possessed != null:
		possessed.possessed = false
		possessed.memory = parasite_pos
	parasite_in = best
	possessed = best
	best.possessed = true
	best.energy = best.max_energy
	parasite_pos = best.pos
	exposed = 0.0
	_spawn_burst(best.pos, C_CYAN, 14, 180.0)
	shake = 0.25


func _check_paradox(h: Host) -> void:
	for o in hosts:
		if o == h or not o.alive:
			continue
		if h.pos.distance_to(o.pos) < PARADOX_DIST:
			_paradox(h, o)
			return
	for a in arrows:
		if h.pos.distance_to(a["pos"]) < PARADOX_DIST:
			arrows.erase(a)
			_spawn_burst(h.pos, Color(1.0, 0.9, 0.5), 22, 260.0)
			shake = 1.0
			_kill_host(h)
			return


func _paradox(h: Host, o: Host) -> void:
	_spawn_burst(h.pos, Color(1.0, 0.55, 0.3), 30, 300.0)
	shake = 1.0
	_kill_host(h)
	_kill_host(o)


func _kill_host(h: Host) -> void:
	if not h.alive:
		return
	h.alive = false
	_spawn_burst(h.pos, Color(1.0, 0.5, 0.3), 16, 220.0)
	if possessed == h:
		possessed = null
		parasite_in = null
		parasite_pos = h.pos
		exposed = 0.0


func _die(why: String) -> void:
	if status != "playing":
		return
	status = "dead"
	message = why
	shake = 0.8
	_spawn_burst(parasite_pos, Color(1.0, 0.4, 0.4), 20, 220.0)


func _check_win() -> void:
	if not door_open:
		return
	var pos := parasite_pos if parasite_in == null else possessed.pos
	if exit_zone.has_point(pos):
		status = "won"
		win_timer = 1.4
		message = "Room cleared"
		_spawn_burst(pos, C_EXIT, 24, 240.0)


# ---------------------------------------------------------------- particles

func _spawn_burst(pos: Vector2, col: Color, count: int, speed: float) -> void:
	for i in count:
		var ang := rng.randf() * TAU
		var sp := speed * (0.35 + rng.randf() * 0.65)
		particles.append({
			"pos": pos,
			"vel": Vector2(cos(ang), sin(ang)) * sp,
			"life": 0.45 + rng.randf() * 0.35,
			"max_life": 0.8,
			"color": col,
			"size": 2.0 + rng.randf() * 3.0,
		})
	if particles.size() > 400:
		particles = particles.slice(particles.size() - 400)


func _update_particles(delta: float) -> void:
	var keep: Array = []
	for p in particles:
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0:
			continue
		p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
		p["vel"] = (p["vel"] as Vector2) * (1.0 - 2.2 * delta)
		keep.append(p)
	particles = keep


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var offset := Vector2.ZERO
	if shake > 0.0:
		offset = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * shake * 8.0
	draw_set_transform(offset, 0.0, Vector2.ONE)

	# room
	draw_rect(Rect2(Vector2.ZERO, VIEW), C_BG)
	draw_rect(Rect2(24.0, 24.0, 1232.0, 672.0), C_FLOOR)
	_draw_grid()

	# exit zone
	var pulse := 0.5 + 0.5 * sin(time_alive * 3.0)
	draw_rect(exit_zone, Color(C_EXIT.r, C_EXIT.g, C_EXIT.b, 0.14 + 0.1 * pulse))
	draw_rect(exit_zone, Color(C_EXIT.r, C_EXIT.g, C_EXIT.b, 0.55), false, 2.0)

	# walls
	for w in walls:
		draw_rect(w, C_WALL)
		var r: Rect2 = w
		draw_rect(Rect2(r.position, Vector2(r.size.x, min(3.0, r.size.y))), C_WALL_EDGE)

	# door
	var door_col := C_EXIT if door_open else Color(0.62, 0.4, 0.18)
	draw_rect(door, door_col.darkened(0.25))
	draw_rect(door.grow(-3.0), door_col)

	# ghost trail of the possessed host
	if possessed != null and possessed.alive:
		_draw_trail(possessed)

	# arrows
	for a in arrows:
		var ap: Vector2 = a["pos"]
		var av: Vector2 = a["vel"]
		var back: Vector2 = ap - av.normalized() * 26.0
		draw_line(back, ap, Color(1.0, 0.86, 0.45, 0.35), 6.0)
		draw_line(back, ap, Color(1.0, 0.93, 0.62), 3.0)
		draw_circle(ap, 4.0, Color(1.0, 0.97, 0.8))

	# hosts
	for h in hosts:
		if h.alive:
			_draw_host(h)

	# parasite when outside a host
	if parasite_in == null:
		var pr := PARASITE_RADIUS + 2.0 * pulse
		draw_circle(parasite_pos, pr + 10.0, Color(0.55, 1.0, 0.9, 0.10))
		draw_circle(parasite_pos, pr + 5.0, Color(0.55, 1.0, 0.9, 0.22))
		draw_circle(parasite_pos, pr, Color(0.72, 1.0, 0.94))
		# exposed timer ring
		var frac: float = clamp(1.0 - exposed / EXPOSED_LIMIT, 0.0, 1.0)
		draw_arc(parasite_pos, 20.0, -PI / 2.0, -PI / 2.0 + TAU * frac, 28, Color(1.0, 0.55, 0.45, 0.9), 3.0)

	# particles
	for p in particles:
		var c: Color = p["color"]
		var life_frac: float = clamp(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		draw_circle(p["pos"], float(p["size"]) * life_frac, Color(c.r, c.g, c.b, life_frac))

	# rewind overlay
	if rewind_glow > 0.01:
		draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0.3, 0.75, 1.0, 0.07 * rewind_glow))
		var y := 0.0
		while y < VIEW.y:
			draw_line(Vector2(0.0, y), Vector2(VIEW.x, y), Color(0.5, 0.85, 1.0, 0.05 * rewind_glow), 2.0)
			y += 24.0

	_draw_hud()
	_draw_joystick()
	_draw_overlay()


func _draw_grid() -> void:
	var x := 24.0
	while x <= 1256.0:
		draw_line(Vector2(x, 24.0), Vector2(x, 696.0), Color(1.0, 1.0, 1.0, 0.022), 1.0)
		x += 64.0
	var y := 24.0
	while y <= 696.0:
		draw_line(Vector2(24.0, y), Vector2(1256.0, y), Color(1.0, 1.0, 1.0, 0.022), 1.0)
		y += 64.0


func _draw_trail(h: Host) -> void:
	var n: int = h.history.size()
	if n < 2:
		return
	var step := 6
	var i := 0
	var prev := Vector2.ZERO
	var first := true
	while i < n:
		var snap: Dictionary = h.history[i]
		var p: Vector2 = snap["pos"]
		var t: float = float(i) / float(n)
		var alpha: float = 0.05 + 0.5 * t * t
		draw_circle(p, 3.0 + 4.0 * t, Color(0.45, 0.85, 1.0, alpha))
		if not first:
			draw_line(prev, p, Color(0.45, 0.85, 1.0, 0.10 + 0.25 * t), 2.0)
		prev = p
		first = false
		i += step
	# where the rewind will land (oldest point in the window)
	var oldest: Vector2 = h.history[0]["pos"]
	draw_arc(oldest, 9.0, 0.0, TAU, 20, Color(0.45, 0.85, 1.0, 0.55), 2.0)


func _draw_host(h: Host) -> void:
	var base := C_GUARD if h.kind == "guard" else C_ARCHER
	var ang := h.facing.angle()
	if h.possessed:
		var pulse := 0.5 + 0.5 * sin(time_alive * 6.0)
		draw_circle(h.pos, HOST_RADIUS + 16.0 + pulse * 4.0, Color(0.35, 0.9, 1.0, 0.14))
		draw_arc(h.pos, HOST_RADIUS + 10.0, 0.0, TAU, 32, Color(0.45, 0.95, 1.0, 0.85), 3.0)
		base = C_CYAN
	draw_circle(h.pos + Vector2(0.0, 4.0), HOST_RADIUS, Color(0.0, 0.0, 0.0, 0.35))
	draw_circle(h.pos, HOST_RADIUS, base.darkened(0.2))
	draw_circle(h.pos, HOST_RADIUS - 5.0, base)
	# facing marker
	draw_line(h.pos + h.facing * 4.0, h.pos + h.facing * (HOST_RADIUS + 9.0), Color(1, 1, 1, 0.85), 4.0)
	# kind marker
	if h.kind == "guard":
		draw_arc(h.pos, HOST_RADIUS + 5.0, ang - 0.7, ang + 0.7, 14, Color(1.0, 0.9, 0.65, 0.9), 3.0)
	else:
		draw_arc(h.pos, HOST_RADIUS + 5.0, ang - 0.9, ang + 0.9, 16, Color(0.75, 1.0, 0.8, 0.9), 2.5)
		draw_line(h.pos + h.facing * (HOST_RADIUS + 2.0), h.pos + h.facing * (HOST_RADIUS + 12.0), Color(0.75, 1.0, 0.8, 0.9), 2.5)
	# hp pips
	for k in h.max_hp:
		var pc := Color(1.0, 0.42, 0.42) if k < h.hp else Color(0.28, 0.3, 0.36)
		draw_circle(h.pos + Vector2(-16.0 + 16.0 * k, -34.0), 4.0, pc)
	# rewind energy arc on the possessed host
	if h.possessed and h.max_energy > 0.0:
		var frac: float = clamp(h.energy / h.max_energy, 0.0, 1.0)
		draw_arc(h.pos, HOST_RADIUS + 18.0, -PI / 2.0, -PI / 2.0 + TAU * frac, 32, Color(0.45, 0.85, 1.0, 0.9), 4.0)


func _draw_hud() -> void:
	# level name
	draw_string(font, Vector2(40.0, 46.0), "LEVEL %d  ·  %s" % [level_index + 1, level_name.to_upper()],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.72, 0.8, 0.9))
	# status line
	var hud := ""
	if parasite_in == null:
		hud = "OUTSIDE A HOST — %.1fs left" % max(EXPOSED_LIMIT - exposed, 0.0)
	else:
		hud = "HOST: %s   HP %d   REWIND %.1fs" % [possessed.kind.to_upper(), possessed.hp, possessed.energy]
	draw_string(font, Vector2(40.0, 76.0), hud, HORIZONTAL_ALIGNMENT_LEFT, -1, 20,
		Color(1.0, 0.62, 0.55) if parasite_in == null else Color(0.85, 0.92, 1.0))

	# door chip
	var door_txt := "DOOR OPEN" if door_open else "DOOR CLOSED"
	var door_col := C_EXIT if door_open else Color(0.8, 0.55, 0.3)
	draw_string(font, Vector2(980.0, 46.0), door_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, door_col)

	# hint
	var hint := ""
	if parasite_in == null:
		hint = "Drag to move  ·  tap POSSESS near a host (within 120 px)  ·  you die in 3 s outside"
	else:
		hint = "Hold REWIND to undo this host  ·  only a Guard can open the door  ·  walk into the green exit"
	draw_string(font, Vector2(40.0, 700.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.55, 0.6, 0.7))


func _draw_joystick() -> void:
	if not joystick_active:
		return
	draw_arc(joystick_origin, 70.0, 0.0, TAU, 40, Color(1.0, 1.0, 1.0, 0.18), 3.0)
	draw_circle(joystick_origin, 70.0, Color(1.0, 1.0, 1.0, 0.04))
	var knob := joystick_origin + joystick_dir * 70.0
	draw_circle(knob, 26.0, Color(0.5, 0.85, 1.0, 0.55))


func _draw_overlay() -> void:
	if banner > 0.0 and status == "playing":
		var a: float = clamp(banner, 0.0, 1.0)
		draw_rect(Rect2(340.0, 300.0, 600.0, 120.0), Color(0.05, 0.07, 0.1, 0.75 * a))
		draw_rect(Rect2(340.0, 300.0, 600.0, 120.0), Color(0.45, 0.85, 1.0, 0.35 * a), false, 2.0)
		draw_string(font, Vector2(380.0, 348.0), "LEVEL %d" % (level_index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.6, 0.85, 1.0, a))
		draw_string(font, Vector2(380.0, 388.0), level_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color(0.95, 0.98, 1.0, a))

	if status == "won":
		draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0.05, 0.2, 0.1, 0.35))
		draw_string(font, Vector2(470.0, 340.0), "ROOM CLEARED", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, C_EXIT)
	elif status == "dead":
		draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0.0, 0.0, 0.0, 0.6))
		draw_string(font, Vector2(410.0, 320.0), "PARASITE DIED", HORIZONTAL_ALIGNMENT_LEFT, -1, 46, Color(1.0, 0.45, 0.42))
		draw_string(font, Vector2(410.0, 366.0), message, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.9, 0.9, 0.92))
		draw_string(font, Vector2(410.0, 410.0), "Press RESTART (or Enter) to try again", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.75, 0.78, 0.85))
	elif status == "all_clear":
		draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0.05, 0.2, 0.1, 0.45))
		draw_string(font, Vector2(400.0, 330.0), "ALL ROOMS CLEARED", HORIZONTAL_ALIGNMENT_LEFT, -1, 46, C_EXIT)
		draw_string(font, Vector2(400.0, 376.0), "Prototype complete — press RESTART to play again", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.9, 0.95, 0.95))
