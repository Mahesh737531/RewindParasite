extends Node2D
## Rewind Parasite — prototype
## One room, Guard + Archer, possession, rewind, paradox.
## Fixed 60 Hz timestep, every host owns its own history buffer.

const VIEW := Vector2(1280.0, 720.0)
const HISTORY_MAX := 300          # 5 s at 60 Hz
const REWIND_RATE := 3.0          # seconds of history rewound per second held
const EXPOSED_LIMIT := 3.0        # seconds the parasite survives outside a host
const PARASITE_SPEED := 230.0
const POSSESS_RANGE := 110.0
const PARADOX_DIST := 30.0
const HOST_RADIUS := 18.0
const PARASITE_RADIUS := 8.0
const ARROW_SPEED := 420.0
const ARROW_LIFE := 3.0
const GUARD_RANGE := 46.0
const ARCHER_RANGE := 520.0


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


var walls: Array = []
var door: Rect2 = Rect2()
var door_open := false
var exit_zone: Rect2 = Rect2()
var hosts: Array = []
var arrows: Array = []
var parasite_pos := Vector2.ZERO
var parasite_in: Host = null
var exposed := 0.0
var possessed: Host = null
var rewind_held := false
var joystick_active := false
var joystick_origin := Vector2.ZERO
var joystick_dir := Vector2.ZERO
var status := "playing"
var message := ""
var font: Font
var ui_layer: CanvasLayer
var possess_btn: Button
var rewind_btn: Button
var restart_btn: Button


func _ready() -> void:
	font = ThemeDB.fallback_font
	_build_ui()
	_load_level()


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	possess_btn = Button.new()
	possess_btn.text = "POSSESS"
	possess_btn.position = Vector2(1040.0, 566.0)
	possess_btn.size = Vector2(210.0, 130.0)
	possess_btn.add_theme_font_size_override("font_size", 30)
	possess_btn.pressed.connect(_try_possess)
	ui_layer.add_child(possess_btn)

	rewind_btn = Button.new()
	rewind_btn.text = "REWIND"
	rewind_btn.position = Vector2(820.0, 566.0)
	rewind_btn.size = Vector2(210.0, 130.0)
	rewind_btn.add_theme_font_size_override("font_size", 30)
	rewind_btn.button_down.connect(_on_rewind_down)
	rewind_btn.button_up.connect(_on_rewind_up)
	ui_layer.add_child(rewind_btn)

	restart_btn = Button.new()
	restart_btn.text = "RESTART"
	restart_btn.position = Vector2(1120.0, 16.0)
	restart_btn.size = Vector2(140.0, 44.0)
	restart_btn.add_theme_font_size_override("font_size", 18)
	restart_btn.pressed.connect(_restart)
	ui_layer.add_child(restart_btn)


func _on_rewind_down() -> void:
	rewind_held = true


func _on_rewind_up() -> void:
	rewind_held = false


func _load_level() -> void:
	walls.clear()
	hosts.clear()
	arrows.clear()
	door_open = false
	status = "playing"
	message = ""
	exposed = 0.0
	parasite_in = null
	possessed = null

	var f := FileAccess.open("res://data/level_1.json", FileAccess.READ)
	if f == null:
		push_error("level_1.json missing")
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("level_1.json invalid")
		return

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
	_load_level()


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
			_die("Parasite dried out")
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

	if h.kind == "guard" and h.pos.distance_to(door.get_center()) < 80.0:
		door_open = true


func _update_ai_host(h: Host, delta: float) -> void:
	var target := parasite_pos if parasite_in == null else possessed.pos
	h.memory = target
	var dir := target - h.pos
	if dir.length() > 1.0:
		dir = dir.normalized()
	else:
		dir = Vector2.ZERO
	if dir.length() > 0.0:
		h.facing = dir
		h.pos = _move_circle(h.pos, dir * h.speed * delta, HOST_RADIUS)
	_record(h)

	if h.kind == "guard":
		h.attack_cd = max(h.attack_cd - delta, 0.0)
		if h.attack_cd <= 0.0 and h.pos.distance_to(target) < GUARD_RANGE:
			h.attack_cd = 1.0
			_guard_hit(h, target)
	elif h.kind == "archer":
		h.fire_cd = max(h.fire_cd - delta, 0.0)
		if h.fire_cd <= 0.0 and h.pos.distance_to(target) < ARCHER_RANGE:
			h.fire_cd = 1.6
			_fire_arrow(h, target)


func _guard_hit(h: Host, target: Vector2) -> void:
	if parasite_in == null:
		if parasite_pos.distance_to(h.pos) < GUARD_RANGE:
			_die("Guard killed the parasite")
		return
	if possessed != null and possessed.pos.distance_to(h.pos) < GUARD_RANGE:
		possessed.hp -= 1
		if possessed.hp <= 0:
			_kill_host(possessed)


func _fire_arrow(h: Host, target: Vector2) -> void:
	var dir := (target - h.pos)
	if dir.length() < 1.0:
		return
	dir = dir.normalized()
	arrows.append({
		"pos": h.pos + dir * 22.0,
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
			continue
		if parasite_in == null and pos.distance_to(parasite_pos) < 14.0:
			_die("Archer's arrow hit the parasite")
			return
		if possessed != null and pos.distance_to(possessed.pos) < HOST_RADIUS:
			possessed.hp -= 1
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
			_kill_host(h)
			return


func _paradox(h: Host, o: Host) -> void:
	_kill_host(h)
	_kill_host(o)


func _kill_host(h: Host) -> void:
	if not h.alive:
		return
	h.alive = false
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


func _check_win() -> void:
	if not door_open:
		return
	var pos := parasite_pos if parasite_in == null else possessed.pos
	if exit_zone.has_point(pos):
		status = "won"
		message = "Escaped through the door"


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0.04, 0.05, 0.07))
	draw_rect(Rect2(24.0, 24.0, 1232.0, 672.0), Color(0.08, 0.09, 0.12))
	draw_rect(exit_zone, Color(0.2, 0.9, 0.45, 0.22))
	draw_rect(exit_zone, Color(0.2, 0.9, 0.45, 0.6), false, 2.0)

	for w in walls:
		draw_rect(w, Color(0.24, 0.26, 0.32))
	draw_rect(door, Color(0.2, 0.75, 0.35) if door_open else Color(0.6, 0.38, 0.16))

	# ghost trail of the possessed host — where a rewind will take it
	if possessed != null and possessed.alive:
		var n: int = possessed.history.size()
		var i := 0
		while i < n:
			var snap: Dictionary = possessed.history[i]
			var p: Vector2 = snap["pos"]
			var alpha: float = 0.08 + 0.35 * (float(i) / float(max(n, 1)))
			draw_circle(p, 3.0, Color(0.4, 0.8, 1.0, alpha))
			i += 6

	for a in arrows:
		var ap: Vector2 = a["pos"]
		var av: Vector2 = a["vel"]
		draw_line(ap, ap - av.normalized() * 16.0, Color(1.0, 0.85, 0.4), 3.0)

	for h in hosts:
		if not h.alive:
			continue
		var col := Color(0.95, 0.6, 0.2) if h.kind == "guard" else Color(0.35, 0.85, 0.5)
		if h.possessed:
			draw_circle(h.pos, HOST_RADIUS + 10.0, Color(0.4, 0.9, 1.0, 0.22))
			col = Color(0.45, 0.9, 1.0)
		draw_circle(h.pos, HOST_RADIUS, col)
		if h.kind == "archer":
			draw_circle(h.pos, 7.0, Color(0.05, 0.1, 0.08))
		# hp pips
		for k in h.max_hp:
			var pc := Color(0.95, 0.3, 0.3) if k < h.hp else Color(0.25, 0.25, 0.3)
			draw_circle(h.pos + Vector2(-16.0 + 16.0 * k, -30.0), 3.5, pc)

	if parasite_in == null:
		draw_circle(parasite_pos, PARASITE_RADIUS, Color(0.6, 1.0, 0.9))
		draw_circle(parasite_pos, PARASITE_RADIUS + 4.0, Color(0.6, 1.0, 0.9, 0.25))

	# HUD
	var hud := ""
	if parasite_in == null:
		hud = "OUTSIDE HOST — %.1fs left" % max(EXPOSED_LIMIT - exposed, 0.0)
	else:
		hud = "HOST: %s   HP %d   REWIND %.1fs" % [possessed.kind.to_upper(), possessed.hp, possessed.energy]
	hud += "    DOOR: %s" % ("OPEN" if door_open else "CLOSED")
	draw_string(font, Vector2(40.0, 60.0), hud, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.85, 0.9, 0.95))

	if status == "dead":
		draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0, 0, 0, 0.55))
		draw_string(font, Vector2(420.0, 330.0), "PARASITE DIED", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Color(1.0, 0.45, 0.4))
		draw_string(font, Vector2(420.0, 380.0), message, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.9, 0.9, 0.9))
		draw_string(font, Vector2(420.0, 430.0), "Press RESTART (or Enter) to try again", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.8, 0.8, 0.85))
	elif status == "won":
		draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0, 0, 0, 0.55))
		draw_string(font, Vector2(430.0, 340.0), "PROTOTYPE ROOM CLEARED", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color(0.5, 1.0, 0.6))
		draw_string(font, Vector2(430.0, 390.0), message, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.9, 0.9, 0.9))
