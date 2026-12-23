extends Node2D

# War GTR Racing — Godot 4.x

const W := 1280.0
const H := 720.0
const GRAVITY := 1450.0
const WHEEL_BASE := 104.0
const WHEEL_R := 23.0
const SAVE_PATH := "user://war_gtr_save.json"

var car_pos := Vector2(260, 360)
var car_vel := Vector2.ZERO
var car_angle := 0.0
var angular_vel := 0.0
var throttle := 0.0
var brake := 0.0
var camera_x := 0.0
var distance := 0.0
var coins := 0
var fuel := 100.0
var health := 100.0
var ammo := 80
var score := 0

var game_over := false
var paused := false
var fire_cooldown := 0.0
var damage_flash := 0.0
var boost_time := 0.0

var gun_level := 1
var armor_level := 1
var engine_level := 1

var enemies: Array[Dictionary] = []
var bullets: Array[Dictionary] = []
var pickups: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var terrain_cache: Array[Vector2] = []

var touch_left := false
var touch_right := false
var touch_fire := false
var touch_boost := false

var menu_button := Rect2(20, 20, 150, 54)
var shop_open := false
var best_distance := 0.0

var rng := RandomNumberGenerator.new()


func _ready() -> void:
	get_viewport().size_changed.connect(queue_redraw)

	rng.randomize()
	_load_save()
	_generate_world()
	_spawn_wave()

	car_pos = Vector2(260, ground_y(260) - 74)

	set_process(true)


func _generate_world() -> void:
	terrain_cache.clear()

	for i in range(0, 900):
		var x := float(i) * 55.0

		var y := 500.0 \
			+ sin(x * 0.0032) * 75.0 \
			+ sin(x * 0.0085 + 1.3) * 28.0 \
			+ sin(x * 0.0011) * 50.0

		if x > 900 and int(x / 55.0) % 17 == 0:
			y -= rng.randf_range(25, 65)

		terrain_cache.append(Vector2(x, y))

	for i in range(18, 860, 7):

		if rng.randf() < 0.75:
			pickups.append({
				"pos": Vector2(
					terrain_cache[i].x,
					terrain_cache[i].y - rng.randf_range(75, 135)
				),
				"kind": "coin",
				"taken": false
			})

		if i % 53 == 0:
			pickups.append({
				"pos": Vector2(
					terrain_cache[i].x + 50,
					terrain_cache[i].y - 95
				),
				"kind": "fuel",
				"taken": false
			})


func ground_y(x: float) -> float:

	var idx: int = clampi(
		int(x / 55.0),
		0,
		terrain_cache.size() - 2
	)

	var a: Vector2 = terrain_cache[idx]
	var b: Vector2 = terrain_cache[idx + 1]

	return lerpf(
		a.y,
		b.y,
		clampf((x - a.x) / 55.0, 0.0, 1.0)
	)


func _spawn_wave() -> void:

	for i in range(7):

		var x := camera_x + 950 + i * 780 + rng.randf_range(0, 260)

		enemies.append({
			"pos": Vector2(x, ground_y(x) - 42),
			"hp": 2 + int(distance / 3500),
			"cool": rng.randf_range(0.5, 2.5),
			"type": i % 3
		})


func _process(delta: float) -> void:

	if game_over or paused or shop_open:
		queue_redraw()
		return

	var left := Input.is_action_pressed("ui_left") or touch_left
	var right := Input.is_action_pressed("ui_right") or touch_right

	var firing := Input.is_action_pressed("ui_accept") or touch_fire

	var boosting := Input.is_key_pressed(KEY_SHIFT) or touch_boost

	throttle = (1.0 if right else 0.0) - (1.0 if left else 0.0)

	if boosting and fuel > 0.5:
		boost_time = 0.18
		fuel = maxf(0, fuel - delta * 8)
	else:
		boost_time = maxf(0, boost_time - delta)

	var engine_force := 900.0 + engine_level * 115.0

	if boost_time > 0:
		engine_force *= 1.85

	car_vel.x += throttle * engine_force * delta
	car_vel.x *= pow(0.994, delta * 60)

	car_vel.x = clampf(
		car_vel.x,
		-260,
		780 + engine_level * 45
	)

	car_vel.y += GRAVITY * delta
	car_pos += car_vel * delta

	var rear_x := car_pos.x - cos(car_angle) * WHEEL_BASE * 0.5
	var front_x := car_pos.x + cos(car_angle) * WHEEL_BASE * 0.5

	var rear_ground := ground_y(rear_x) - WHEEL_R - 20
	var front_ground := ground_y(front_x) - WHEEL_R - 20

	var target_y := minf(rear_ground, front_ground) - 18

	if car_pos.y > target_y:

		car_pos.y = target_y
		car_vel.y = minf(car_vel.y, 0)

		var target_angle := atan2(
			ground_y(front_x) - ground_y(rear_x),
			WHEEL_BASE
		)

		angular_vel += (target_angle - car_angle) * 11.0 * delta

		car_vel.x *= 0.999

	else:
		angular_vel += -car_angle * 0.45 * delta

	angular_vel *= pow(0.985, delta * 60)

	car_angle += angular_vel * delta
	car_angle = clampf(car_angle, -1.2, 1.2)

	if car_pos.y > H + 350 or absf(car_angle) > 2.8:
		health -= 28 * delta
		car_pos.y = minf(car_pos.y, H + 350)

	if absf(car_angle) > 1.65:
		health -= delta * 12

	if car_vel.x > 40:
		fuel = maxf(0, fuel - delta * (0.32 + car_vel.x / 2400.0))

	if fuel <= 0:
		car_vel.x *= 0.985

	camera_x = maxf(0, car_pos.x - 330)

	distance = maxf(distance, car_pos.x / 10.0)

	fire_cooldown = maxf(0, fire_cooldown - delta)
	damage_flash = maxf(0, damage_flash - delta)

	if firing and fire_cooldown <= 0 and ammo > 0:

		_fire_weapon()

		fire_cooldown = maxf(
			0.095,
			0.32 - gun_level * 0.035
		)

		ammo -= 1

	_update_bullets(delta)
	_update_enemies(delta)
	_update_pickups()
	_update_particles(delta)

	if health <= 0:

		game_over = true

		best_distance = maxf(best_distance, distance)

		_save_game()

	if car_pos.x > 6500 and enemies.size() < 3:
		_spawn_wave()

	queue_redraw()


func _fire_weapon() -> void:

	var direction := Vector2.RIGHT.rotated(car_angle)

	var muzzle := car_pos + Vector2(38, -38).rotated(car_angle)

	bullets.append({
		"pos": muzzle,
		"vel": direction * (980 + gun_level * 90),
		"life": 1.7,
		"enemy": false,
		"damage": 1 + int(gun_level / 3)
	})

	for i in range(4):

		particles.append({
			"pos": muzzle,
			"vel": Vector2(
				rng.randf_range(90, 260),
				rng.randf_range(-100, 100)
			),
			"life": 0.18,
			"max": 0.18,
			"color": Color(1, 0.72, 0.24)
		})


func _update_bullets(delta: float) -> void:

	for b in bullets:

		b.pos += b.vel * delta
		b.life -= delta

		if not b.enemy:

			for e in enemies:

				if b.pos.distance_to(e.pos) < 46 and e.hp > 0:

					e.hp -= b.damage
					b.life = -1

					if e.hp <= 0:

						coins += 8
						score += 100

						_explosion(e.pos)

		else:

			if b.pos.distance_to(car_pos) < 62:

				health -= 7 + armor_level * -0.8

				damage_flash = 0.16
				b.life = -1

	bullets = bullets.filter(
		func(b):
			return b.life > 0 and absf(b.pos.x - camera_x) < 1800
	)

	enemies = enemies.filter(
		func(e):
			return e.hp > 0 or e.pos.x > camera_x - 200
	)


func _update_enemies(delta: float) -> void:

	for e in enemies:

		e.cool -= delta

		if e.cool <= 0 and e.pos.x < camera_x + 1250 and e.pos.x > camera_x - 150:

			var dir: Vector2 = (car_pos - e.pos).normalized()

			bullets.append({
				"pos": e.pos + Vector2(-30, -10),
				"vel": dir * 520,
				"life": 2.4,
				"enemy": true,
				"damage": 1
			})

			e.cool = rng.randf_range(1.3, 2.5)


func _update_pickups() -> void:

	for p in pickups:

		if not p.taken and p.pos.distance_to(car_pos) < 90:

			p.taken = true

			if p.kind == "coin":

				coins += 1
				score += 10

			else:

				fuel = minf(100, fuel + 38)


func _update_particles(delta: float) -> void:

	for p in particles:

		p.pos += p.vel * delta
		p.vel.y += 300 * delta
		p.life -= delta

	particles = particles.filter(
		func(p):
			return p.life > 0
	)


func _explosion(pos: Vector2) -> void:

	for i in range(18):

		var a := rng.randf_range(0, TAU)
		var sp := rng.randf_range(100, 380)

		particles.append({
			"pos": pos,
			"vel": Vector2.RIGHT.rotated(a) * sp,
			"life": rng.randf_range(0.25, 0.65),
			"max": 0.65,
			"color": Color(
				1,
				rng.randf_range(0.25, 0.75),
				0.08
			)
		})


func _draw() -> void:

	_draw_background()
	_draw_terrain()

	for p in pickups:

		if not p.taken and p.pos.x > camera_x - 80 and p.pos.x < camera_x + W + 100:
			_draw_pickup(p)

	for e in enemies:

		if e.hp > 0 and e.pos.x > camera_x - 120 and e.pos.x < camera_x + W + 120:
			_draw_enemy(e)

	for b in bullets:

		var s: Vector2 = b.pos - Vector2(camera_x, 0)

		draw_circle(
			s,
			6 if not b.enemy else 5,
			Color(1, 0.82, 0.32) if not b.enemy else Color(1, 0.25, 0.18)
		)

	for p in particles:

		draw_circle(
			p.pos - Vector2(camera_x, 0),
			3 + 3 * p.life / maxf(0.01, p.max),
			p.color
		)

	_draw_car()
	_draw_hud()

	if shop_open:
		_draw_shop()

	if game_over:
		_draw_game_over()


func _draw_background() -> void:

	var sky := Gradient.new()

	sky.set_color(0, Color("101b31"))
	sky.add_point(0.55, Color("39516b"))
	sky.add_point(1, Color("e18b55"))

	var tex := GradientTexture2D.new()

	tex.gradient = sky
	tex.width = 2
	tex.height = 720

	draw_texture(tex, Vector2.ZERO)

	for layer in range(3):

		var pts := PackedVector2Array([
			Vector2(0, 500 + layer * 38)
		])

		for x in range(0, 1400, 70):

			var wx := x + camera_x * (0.12 + layer * 0.12)

			pts.append(
				Vector2(
					x,
					400 + layer * 60
					+ sin(wx * 0.002 + layer) * 65
					+ sin(wx * 0.006) * 22
				)
			)

		pts.append(Vector2(1400, 720))
		pts.append(Vector2(0, 720))

		draw_colored_polygon(
			pts,
			[
				Color("26384b"),
				Color("34485b"),
				Color("48596a")
			][layer]
		)

	draw_circle(
		Vector2(1040, 145),
		58,
		Color(1, 0.72, 0.46, 0.7)
	)

	for i in range(9):

		var bx := fposmod(
			i * 230.0 - camera_x * 0.35,
			1500.0
		)

		draw_rect(
			Rect2(bx, 470 + sin(bx) * 25, 9, 250),
			Color(0.08, 0.13, 0.17, 0.45)
		)


func _draw_terrain() -> void:

	var pts := PackedVector2Array()

	pts.append(Vector2(-20, 760))

	for i in range(terrain_cache.size()):

		var p := terrain_cache[i]

		if p.x >= camera_x - 100 and p.x <= camera_x + W + 120:
			pts.append(Vector2(p.x - camera_x, p.y))

	pts.append(Vector2(W + 50, 760))

	if pts.size() >= 3:

		draw_colored_polygon(pts, Color("273b32"))

		var edge := PackedVector2Array()

		for p in pts:

			if p.y < 750:
				edge.append(p)

		if edge.size() > 1:
			draw_polyline(edge, Color("b0a078"), 7, true)

	for i in range(0, 80):

		var wx := camera_x + i * 95 + fposmod(i * 37, 75)

		var gy := ground_y(wx)

		if wx > camera_x - 30 and wx < camera_x + W + 30:

			draw_line(
				Vector2(wx-camera_x, gy-3),
				Vector2(wx-camera_x+7, gy-13),
				Color("78906b"),
				3
			)


func _draw_car() -> void:

	var s := car_pos - Vector2(camera_x, 0)

	var body := Transform2D(car_angle, s)

	for off in [Vector2(-52, 18), Vector2(52, 18)]:

		var wp: Vector2 = body * off

		draw_circle(wp, 25, Color("11151d"))
		draw_circle(wp, 14, Color("66717b"))
		draw_circle(wp, 5, Color("c3cbd1"))

		for k in range(6):

			draw_line(
				wp + Vector2.RIGHT.rotated(k*TAU/6)*15,
				wp + Vector2.RIGHT.rotated(k*TAU/6)*23,
				Color("202b34"),
				3
			)

	var shell := PackedVector2Array([
		Vector2(-88, 8),
		Vector2(-75,-24),
		Vector2(-35,-39),
		Vector2(38,-37),
		Vector2(78,-12),
		Vector2(90,9),
		Vector2(82,22),
		Vector2(-82,22)
	])

	var transformed := PackedVector2Array()

	for p in shell:
		transformed.append(body * p)

	draw_colored_polygon(transformed, Color("d84d35"))

	draw_polyline(
		transformed + PackedVector2Array([transformed[0]]),
		Color("ffb078"),
		3,
		true
	)

	var cab := PackedVector2Array([
		body*Vector2(-42,-30),
		body*Vector2(-22,-59),
		body*Vector2(30,-58),
		body*Vector2(53,-26)
	])

	draw_colored_polygon(cab, Color("243746"))

	draw_polyline(
		cab + PackedVector2Array([cab[0]]),
		Color("9cc7d0"),
		3
	)

	var gun_base := body * Vector2(8,-48)

	draw_rect(
		Rect2(gun_base.x-13, gun_base.y-5, 27, 11),
		Color("303943")
	)

	draw_line(
		gun_base,
		gun_base + Vector2(54,-10).rotated(car_angle),
		Color("bfc7c8"),
		8
	)

	draw_circle(body * Vector2(-67,-1), 5, Color("fff0a0"))
	draw_circle(body * Vector2(69,-1), 5, Color("fff0a0"))

	if boost_time > 0:

		draw_colored_polygon(
			PackedVector2Array([
				body*Vector2(-86,0),
				body*Vector2(-130,-12),
				body*Vector2(-120,0),
				body*Vector2(-130,12)
			]),
			Color(1,0.55,0.1,0.85)
		)


func _draw_pickup(p: Dictionary) -> void:

	var s: Vector2 = p.pos - Vector2(camera_x, 0)

	if p.kind == "coin":

		draw_circle(s, 15, Color("ffcf4c"))
		draw_circle(s, 10, Color("fff0a0"))

		draw_string(
			ThemeDB.fallback_font,
			s + Vector2(-4,5),
			"$",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			16,
			Color("98611c")
		)

	else:

		draw_rect(
			Rect2(s.x-12,s.y-16,24,32),
			Color("4dbb78"),
			true
		)

		draw_rect(
			Rect2(s.x-6,s.y-21,12,6),
			Color("b6e4a6"),
			true
		)

		draw_string(
			ThemeDB.fallback_font,
			s+Vector2(-5,5),
			"+",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			18,
			Color.WHITE
		)


func _draw_enemy(e: Dictionary) -> void:

	var s: Vector2 = e.pos - Vector2(camera_x, 0)

	var col: Color = [
		Color("5b8790"),
		Color("6b6d79"),
		Color("9b533b")
	][int(e.type)]

	draw_circle(s+Vector2(-24,17), 13, Color("141a20"))
	draw_circle(s+Vector2(24,17), 13, Color("141a20"))

	draw_rect(
		Rect2(s.x-48,s.y-19,96,34),
		col,
		true
	)

	draw_rect(
		Rect2(s.x-18,s.y-34,40,20),
		Color("293746"),
		true
	)

	draw_line(
		s+Vector2(0,-29),
		s+Vector2(53,-43),
		Color("c4cbd0"),
		6
	)

	draw_rect(
		Rect2(s.x-34,s.y-48,68,5),
		Color("351f20"),
		true
	)

	draw_rect(
		Rect2(
			s.x-34,
			s.y-48,
			68*float(e.hp)/maxf(2, 2+int(distance/3500)),
			5
		),
		Color("f05c4b"),
		true
	)


func _draw_hud() -> void:

	draw_rect(
		Rect2(0,0,W,90),
		Color(0.025,0.04,0.07,0.72),
		true
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(28,38),
		"WAR GTR",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		25,
		Color("ffb45c")
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(30,65),
		"RACING  /  SURVIVE THE RUN",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		Color("a9b8c5")
	)

	_draw_bar(
		Vector2(330,26),
		180,
		fuel,
		Color("f2b84b"),
		"FUEL"
	)

	_draw_bar(
		Vector2(555,26),
		180,
		health,
		Color("ed5b52"),
		"ARMOR"
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(790,42),
		"DIST  %dm" % int(distance),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		Color.WHITE
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(1000,42),
		"◆ %d     AMMO %d" % [coins, ammo],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		19,
		Color("ffda6b")
	)

	# LEFT
	_draw_button(
		Rect2(30, H-115, 105, 85),
		"◀",
		Color(0.12,0.2,0.3,0.8)
	)

	# RIGHT
	_draw_button(
		Rect2(150, H-115, 105, 85),
		"▶",
		Color(0.12,0.2,0.3,0.8)
	)

	# BOOST
	_draw_button(
		Rect2(W-260, H-115, 105, 85),
		"BOOST",
		Color(0.75,0.3,0.08,0.85)
	)

	# FIRE
	_draw_button(
		Rect2(W-135, H-115, 105, 85),
		"FIRE",
		Color(0.65,0.12,0.1,0.9)
	)

	# UPGRADE - TOP RIGHT
	_draw_button(
		Rect2(W-180, 100, 150, 55),
		"UPGRADE",
		Color(0.65,0.35,0.08,0.9)
	)

	if damage_flash > 0:

		draw_rect(
			Rect2(0,0,W,H),
			Color(1,0,0,damage_flash*0.35),
			true
		)


func _draw_bar(
	pos: Vector2,
	width: float,
	value: float,
	color: Color,
	label: String
) -> void:

	draw_string(
		ThemeDB.fallback_font,
		pos+Vector2(0,-5),
		label,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		Color("b9c5cf")
	)

	draw_rect(
		Rect2(pos.x,pos.y,width,13),
		Color("263342"),
		true
	)

	draw_rect(
		Rect2(
			pos.x,
			pos.y,
			width*clampf(value/100,0,1),
			13
		),
		color,
		true
	)


func _draw_button(
	rect: Rect2,
	label: String,
	color: Color
) -> void:

	draw_rect(rect, color, true)

	draw_rect(
		rect,
		Color(1,1,1,0.5),
		false,
		2
	)

	draw_string(
		ThemeDB.fallback_font,
		rect.position+Vector2(0,rect.size.y*0.62),
		label,
		HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x,
		23,
		Color.WHITE
	)


func _draw_shop() -> void:

	draw_rect(
		Rect2(0,0,W,H),
		Color(0,0,0,0.72),
		true
	)

	draw_rect(
		Rect2(330,115,620,490),
		Color("172638"),
		true
	)

	draw_rect(
		Rect2(330,115,620,490),
		Color("e9a45b"),
		false,
		3
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(390,175),
		"GARAGE / FIELD UPGRADES",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		30,
		Color("ffc36d")
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(390,235),
		"ENGINE  Lv.%d     Cost: %d" % [engine_level, 35*engine_level],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22,
		Color.WHITE
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(390,305),
		"GUN     Lv.%d     Cost: %d" % [gun_level, 30*gun_level],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22,
		Color.WHITE
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(390,375),
		"ARMOR   Lv.%d     Cost: %d" % [armor_level, 25*armor_level],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22,
		Color.WHITE
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(390,465),
		"Tap upgrade rows to buy  |  [U] close",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		16,
		Color("aebdcb")
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(390,520),
		"CREDITS: %d" % coins,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		21,
		Color("ffdc71")
	)


func _draw_game_over() -> void:

	draw_rect(
		Rect2(0,0,W,H),
		Color(0,0,0,0.72),
		true
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(0,270),
		"VEHICLE DESTROYED",
		HORIZONTAL_ALIGNMENT_CENTER,
		W,
		48,
		Color("ff725c")
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(0,330),
		"DISTANCE  %dm     SCORE  %d" % [int(distance),score],
		HORIZONTAL_ALIGNMENT_CENTER,
		W,
		23,
		Color.WHITE
	)

	draw_string(
		ThemeDB.fallback_font,
		Vector2(0,405),
		"TAP TO RESTART",
		HORIZONTAL_ALIGNMENT_CENTER,
		W,
		22,
		Color("ffd17b")
	)


# ==========================================
# INPUT SYSTEM - FIXED
# ==========================================

func _input(event: InputEvent) -> void:

	if event is InputEventKey and event.pressed and not event.echo:

		if event.keycode == KEY_U and not game_over:
			shop_open = not shop_open

		if event.keycode == KEY_ESCAPE:
			paused = not paused

		if event.keycode == KEY_R and game_over:
			_restart()

	if event is InputEventScreenTouch:

		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position

		if event.pressed:

			_handle_pointer_press(p)

		else:

			touch_left = false
			touch_right = false
			touch_fire = false
			touch_boost = false

	if event is InputEventMouseButton:

		if event.button_index == MOUSE_BUTTON_LEFT:

			if event.pressed:

				var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position

				_handle_pointer_press(p)

			else:

				touch_left = false
				touch_right = false
				touch_fire = false
				touch_boost = false


func _handle_pointer_press(p: Vector2) -> void:

	if game_over:

		_restart()
		return

	if shop_open:

		if p.y > 200 and p.y < 270:
			_buy("engine")

		elif p.y > 270 and p.y < 340:
			_buy("gun")

		elif p.y > 340 and p.y < 410:
			_buy("armor")

		elif p.y < 170:
			shop_open = false

		return

	# LEFT
	if Rect2(30, H-115, 105, 85).has_point(p):

		touch_left = true
		return

	# RIGHT
	if Rect2(150, H-115, 105, 85).has_point(p):

		touch_right = true
		return

	# BOOST
	if Rect2(W-260, H-115, 105, 85).has_point(p):

		touch_boost = true
		return

	# FIRE
	if Rect2(W-135, H-115, 105, 85).has_point(p):

		touch_fire = true
		return

	# UPGRADE - TOP OF SCREEN
	if Rect2(W-180, 100, 150, 55).has_point(p):

		shop_open = true
		return


# ==========================================
# UPGRADE SYSTEM
# ==========================================

func _buy(kind: String) -> void:

	var cost := 35*engine_level if kind == "engine" else (
		30*gun_level if kind == "gun" else 25*armor_level
	)

	if coins < cost:
		return

	coins -= cost

	if kind == "engine":

		engine_level += 1

	elif kind == "gun":

		gun_level += 1
		ammo += 35

	else:

		armor_level += 1
		health = minf(100, health+20)

	_save_game()


# ==========================================
# RESTART
# ==========================================

func _restart() -> void:

	car_pos = Vector2(260, ground_y(260)-74)

	car_vel = Vector2.ZERO
	car_angle = 0
	angular_vel = 0

	camera_x = 0
	distance = 0

	fuel = 100
	health = 100
	ammo = 80
	score = 0

	game_over = false

	bullets.clear()
	enemies.clear()
	particles.clear()

	_spawn_wave()


# ==========================================
# SAVE SYSTEM
# ==========================================

func _save_game() -> void:

	var f := FileAccess.open(
		SAVE_PATH,
		FileAccess.WRITE
	)

	if f:

		f.store_string(
			JSON.stringify({
				"best": best_distance,
				"coins": coins,
				"engine": engine_level,
				"gun": gun_level,
				"armor": armor_level
			})
		)


func _load_save() -> void:

	if not FileAccess.file_exists(SAVE_PATH):
		return

	var f := FileAccess.open(
		SAVE_PATH,
		FileAccess.READ
	)

	var d = JSON.parse_string(
		f.get_as_text()
	) if f else null

	if d is Dictionary:

		best_distance = float(d.get("best",0))

		coins = int(d.get("coins",0))

		engine_level = int(d.get("engine",1))

		gun_level = int(d.get("gun",1))

		armor_level = int(d.get("armor",1))
