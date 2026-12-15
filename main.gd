extends Node2D
## Bubble shooter: aim by dragging, shoot by tapping.

const R := 40.0
const DY := R * 1.7320508
const GRID_X := 40.0
const ROOF_Y := 90.0
const ROWS := 14
const LOSE_ROW := 12
const SPEED := 1800.0
const CANNON := Vector2(360, 1150)
const MAX_ANGLE := deg_to_rad(80.0)
const TAP_SLOP := 24.0
const COLORS := [
	Color("f5d02e"), # yellow
	Color("e8433f"), # red
	Color("4cc95a"), # green
	Color("3f7ff0"), # blue
]

const RAINBOW := 4              # special multicolor ball: becomes the color that makes the biggest group
const MEGA := 5                 # special type: mega ball (kind only; on the board it is a normal color + flag)
const PAINT := 9                # special type: paint ball (kind only; on the board it is a normal color + flag)
const PAINT_FLAG := 256         # flag bit on a queue/projectile value: this ball is a paint ball
const BOMB := 8                 # special type: bomb ball (kind only; on the board it is a normal color + flag)
const BOMB_FLAG := 128          # flag bit on a queue/projectile value: this ball is a bomb ball
const BOMB_TURNS := 3           # shots after landing before a bomb explodes
const POWER := 7                # special type: power ball (kind only; on the board it is a normal color + flag)
const POWER_FLAG := 64          # flag bit on a queue/projectile value: this ball is a power ball
const POWER_MULT := 3           # a combo that pops a power ball scores this many times more
const SLOW := 6                 # special type: slow ball (kind only; on the board it is a normal color + flag)
const SLOW_FLAG := 32           # flag bit on a queue/projectile value: this ball is a slow ball
const COLOR_MASK := 15          # low bits of a value hold the color / kind
const MEGA_FLAG := 16           # flag bit on a queue/projectile value: this ball is a mega ball
const MEGA_BONUS := 2           # extra points per ball scored, for each mega ball on the board (additive)
const DESCEND_EVERY := 8         # shots between roof descents (the roof drops 1 row)
const BAG_NORMAL := 5           # normal balls in the bag at the start
const SPECIAL_EVERY := 200      # points needed to add a special ball to the bag

enum State { AIM, FLYING, OVER }

var grid: Array = []          # grid[row][col] = color index or -1
var state := State.AIM
var angle := 0.0              # radians from straight up, + is right
var queue: Array = []         # [current, next1, next2]
var proj_pos := Vector2.ZERO
var proj_dir := Vector2.UP
var proj_color := 0
var score := 0
var level := 1
var bag_specials: Array = []   # special balls in the bag (RAINBOW / MEGA), drawn with replacement
var paints := {}              # Vector2i -> true for paint balls on the board (they chain with each other)
var bombs := {}               # Vector2i -> turns left for bomb balls on the board
var power := {}               # Vector2i -> true for power balls on the board
var slow := {}                # Vector2i -> true for slow balls on the board (each adds 1 shot before the roof drops)
var mega := {}                # Vector2i -> true for mega balls on the board
var stagger := 0              # flips on every roof descent so rows can shift by one and stay alternating
var shots := 0                # shots since the last roof descent
var shift_anim := 0.0         # px; grid draws this far up and eases back down after a descent
var bonus := 0               # current extra points per ball (MEGA_BONUS * mega balls on board)
var next_special_at := SPECIAL_EVERY
var falling: Array = []       # {pos, vel, color}
var popping: Array = []       # {pos, color, t}
var popups: Array = []        # {pos, text, t} floating score labels

var menu_open := false
const MENU_BUTTON := Rect2(8, 0, 96, 96)
const RESTART_BUTTON := Rect2(210, 860, 300, 76)

var pressing := false
var press_start := Vector2.ZERO
var dragged := false


func _ready() -> void:
	randomize()
	_new_game()


func _new_game() -> void:
	score = 0
	level = 1
	bag_specials.clear()
	next_special_at = SPECIAL_EVERY
	_new_level()


func _new_level() -> void:
	stagger = 0
	shots = 0
	shift_anim = 0.0
	mega.clear()
	slow.clear()
	power.clear()
	bombs.clear()
	paints.clear()
	popups.clear()
	bonus = 0
	grid.clear()
	for r in ROWS:
		var row := []
		row.resize(_cols(r))
		row.fill(-1)
		grid.append(row)
	var filled := mini(4 + level, 9)
	for r in filled:
		for c in _cols(r):
			grid[r][c] = randi() % COLORS.size()
	queue = [_random_color(), _random_color(), _random_color()]
	angle = 0.0
	state = State.AIM


func _cols(r: int) -> int:
	return 8 if (r + stagger) % 2 == 0 else 7


func _cell_pos(r: int, c: int) -> Vector2:
	return Vector2(GRID_X + R + c * 2.0 * R + ((r + stagger) % 2) * R, ROOF_Y + R + r * DY)


func _present_colors() -> Array:
	var found := {}
	for r in ROWS:
		for c in _cols(r):
			if grid[r][c] >= 0:
				found[grid[r][c]] = true
	return found.keys()


func _random_color() -> int:
	return randi() % COLORS.size()


func _neighbors(r: int, c: int) -> Array:
	var out := []
	var offs: Array
	if (r + stagger) % 2 == 0:
		offs = [[0, -1], [0, 1], [-1, -1], [-1, 0], [1, -1], [1, 0]]
	else:
		offs = [[0, -1], [0, 1], [-1, 0], [-1, 1], [1, 0], [1, 1]]
	for o in offs:
		var nr: int = r + o[0]
		var nc: int = c + o[1]
		if nr >= 0 and nr < ROWS and nc >= 0 and nc < _cols(nr):
			out.append(Vector2i(nr, nc))
	return out


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and (menu_open or MENU_BUTTON.has_point(event.position)):
			# the menu button toggles the menu; when open, the restart button restarts, any other tap closes it
			if menu_open and RESTART_BUTTON.has_point(event.position):
				_new_game()
				menu_open = false
			else:
				menu_open = not menu_open
			pressing = false
		elif event.pressed:
			pressing = true
			dragged = false
			press_start = event.position
		else:
			if pressing and not dragged:
				_tap()
			pressing = false
	elif event is InputEventMouseMotion and pressing:
		if not dragged and event.position.distance_to(press_start) > TAP_SLOP:
			dragged = true
		if dragged:
			_aim_at(event.position)


func _aim_at(p: Vector2) -> void:
	var d := p - CANNON
	if d.y > -20.0:
		d.y = -20.0
	angle = clampf(atan2(d.x, -d.y), -MAX_ANGLE, MAX_ANGLE)


func _tap() -> void:
	if state == State.OVER:
		_new_game()
	elif state == State.AIM and shift_anim < 1.0:
		_shoot()


func _shoot() -> void:
	proj_color = queue[0]
	proj_pos = CANNON
	proj_dir = Vector2(sin(angle), -cos(angle))
	state = State.FLYING


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	if state == State.FLYING and not menu_open:
		_step_projectile(delta)
	_update_effects(delta)
	queue_redraw()


func _collides(p: Vector2) -> bool:
	if p.y - R <= ROOF_Y:
		return true
	for r in ROWS:
		for c in _cols(r):
			if grid[r][c] >= 0 and p.distance_to(_cell_pos(r, c)) < R * 1.85:
				return true
	return false


func _step_projectile(delta: float) -> void:
	var dist := SPEED * delta
	while dist > 0.0 and state == State.FLYING:
		var s := minf(dist, 8.0)
		dist -= s
		proj_pos += proj_dir * s
		var left := GRID_X + R
		var right := GRID_X + 16.0 * R - R
		if proj_pos.x < left:
			proj_pos.x = left + (left - proj_pos.x)
			proj_dir.x = absf(proj_dir.x)
		elif proj_pos.x > right:
			proj_pos.x = right - (proj_pos.x - right)
			proj_dir.x = -absf(proj_dir.x)
		if _collides(proj_pos):
			_land()


func _land() -> void:
	var best := Vector2i(-1, -1)
	var best_d := INF
	for r in ROWS:
		for c in _cols(r):
			if grid[r][c] < 0:
				var d := proj_pos.distance_to(_cell_pos(r, c))
				if d < best_d:
					best_d = d
					best = Vector2i(r, c)
	var is_mega := (proj_color & MEGA_FLAG) != 0
	var is_slow := (proj_color & SLOW_FLAG) != 0
	var is_power := (proj_color & POWER_FLAG) != 0
	var is_bomb := (proj_color & BOMB_FLAG) != 0
	var is_paint := (proj_color & PAINT_FLAG) != 0
	proj_color &= COLOR_MASK
	if proj_color == RAINBOW:
		proj_color = _best_color_for(best)
	grid[best.x][best.y] = proj_color
	if is_mega:
		mega[best] = true
	if is_slow:
		slow[best] = true
	if is_power:
		power[best] = true
	if is_bomb:
		bombs[best] = BOMB_TURNS
	if is_paint:
		paints[best] = true
		_paint_wave(best)
	bonus = MEGA_BONUS * mega.size()

	var group := []
	if not is_paint:  # paint balls never combo
		group = _same_color_group(best)
	if group.size() >= 3:
		var combo := 1
		for cell in group:
			if power.has(cell):
				combo = POWER_MULT  # a power ball in the group: the whole combo scores more
		var blasts := []
		for cell in group:
			if bombs.has(cell):
				blasts.append(cell)  # a bomb popped by a combo explodes too
		for cell in group:
			_pop_cell(cell)
		var gained := group.size() * (10 + bonus)
		for cell in blasts:
			var blast := _blast(cell)
			gained += blast
			popups.append({"pos": _cell_pos(cell.x, cell.y), "text": "BOOM +%d" % blast, "t": 0.0})
		gained += _drop_floating(bonus)
		gained *= combo
		score += gained
		if combo > 1:
			popups.append({"pos": _cell_pos(best.x, best.y), "text": "COMBO x%d  +%d" % [combo, gained], "t": 0.0})
	elif best.x >= LOSE_ROW:
		state = State.OVER
		return

	_tick_bombs(best)

	if _present_colors().is_empty():
		level += 1
		score += 100 + bonus
		_check_special()
		_new_level()
		return

	bonus = MEGA_BONUS * mega.size()
	_check_special()
	_advance_queue()
	state = State.AIM
	shots += 1
	if shots >= _descend_interval():
		shots = 0
		_descend()


## Counts every bomb down by one shot (except the one that just landed) and explodes those that hit zero.
func _tick_bombs(skip: Vector2i) -> void:
	for cell in bombs.keys():
		if cell == skip or not bombs.has(cell):
			continue
		bombs[cell] -= 1
		if bombs[cell] <= 0:
			_explode(cell)


## Destroys every ball next to the cell (and the cell's own ball if still there); returns the points they are worth.
## Bombs caught in the blast explode too, which can chain through the board.
func _blast(cell: Vector2i) -> int:
	var pending := [cell]
	var destroyed := 0
	while not pending.is_empty():
		var c: Vector2i = pending.pop_back()
		var targets := []
		if grid[c.x][c.y] >= 0:
			targets.append(c)
		for n in _neighbors(c.x, c.y):
			if grid[n.x][n.y] >= 0:
				targets.append(n)
		for t in targets:
			if t != c and bombs.has(t):
				pending.append(t)
			_pop_cell(t)
		destroyed += targets.size()
	return destroyed * (10 + bonus)


## A bomb whose countdown ran out: blast, then drop whatever lost its connection to the roof.
func _explode(cell: Vector2i) -> void:
	var gained := _blast(cell)
	gained += _drop_floating(bonus)
	score += gained
	popups.append({"pos": _cell_pos(cell.x, cell.y), "text": "BOOM +%d" % gained, "t": 0.0})


## Repaints every ball touching the paint ball to its color. Paint balls caught in it repaint their own
## neighbors the same way, so the paint chains from paint ball to paint ball. Nothing pops.
func _paint_wave(origin: Vector2i) -> void:
	var color: int = grid[origin.x][origin.y]
	var visited := {origin: true}
	var pending := [origin]
	while not pending.is_empty():
		var c: Vector2i = pending.pop_front()
		for n in _neighbors(c.x, c.y):
			if grid[n.x][n.y] < 0:
				continue
			grid[n.x][n.y] = color
			if paints.has(n) and not visited.has(n):
				visited[n] = true
				pending.append(n)


func _best_color_for(cell: Vector2i) -> int:
	var best := _random_color()
	var best_size := 0
	for color in _present_colors():
		grid[cell.x][cell.y] = color
		var size := _same_color_group(cell).size()
		if size > best_size:
			best_size = size
			best = color
	grid[cell.x][cell.y] = -1
	return best


func _check_special() -> void:
	while score >= next_special_at:
		bag_specials.append([RAINBOW, MEGA, SLOW, POWER, BOMB, PAINT][randi() % 6])
		next_special_at += SPECIAL_EVERY


## Draw from the bag with replacement: each ball in the bag is equally likely.
func _draw_next_ball() -> int:
	if randi() % (BAG_NORMAL + bag_specials.size()) < bag_specials.size():
		var kind: int = bag_specials[randi() % bag_specials.size()]
		if kind == RAINBOW:
			return RAINBOW
		var flag := SLOW_FLAG
		if kind == MEGA:
			flag = MEGA_FLAG
		elif kind == POWER:
			flag = POWER_FLAG
		elif kind == BOMB:
			flag = BOMB_FLAG
		elif kind == PAINT:
			flag = PAINT_FLAG
		return _random_color() | flag
	return _random_color()


func _same_color_group(start: Vector2i) -> Array:
	var color: int = grid[start.x][start.y]
	var seen := {start: true}
	var stack := [start]
	var out := []
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		out.append(cur)
		for n in _neighbors(cur.x, cur.y):
			if not seen.has(n) and grid[n.x][n.y] == color:
				seen[n] = true
				stack.append(n)
	return out


## Color value for drawing a board ball (includes the mega flag).
func _board_value(r: int, c: int) -> int:
	return grid[r][c] | (MEGA_FLAG if mega.has(Vector2i(r, c)) else 0) | (SLOW_FLAG if slow.has(Vector2i(r, c)) else 0) | (POWER_FLAG if power.has(Vector2i(r, c)) else 0) | (BOMB_FLAG if bombs.has(Vector2i(r, c)) else 0) | (PAINT_FLAG if paints.has(Vector2i(r, c)) else 0)


func _pop_cell(cell: Vector2i) -> void:
	popping.append({"pos": _cell_pos(cell.x, cell.y), "color": _board_value(cell.x, cell.y), "t": 0.0})
	mega.erase(cell)
	power.erase(cell)
	bombs.erase(cell)
	paints.erase(cell)
	slow.erase(cell)
	grid[cell.x][cell.y] = -1


## Drops balls no longer attached to the roof; returns the points they are worth.
func _drop_floating(extra: int) -> int:
	var gained := 0
	var seen := {}
	var stack := []
	for c in _cols(0):
		if grid[0][c] >= 0:
			var v := Vector2i(0, c)
			seen[v] = true
			stack.append(v)
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		for n in _neighbors(cur.x, cur.y):
			if not seen.has(n) and grid[n.x][n.y] >= 0:
				seen[n] = true
				stack.append(n)
	for r in ROWS:
		for c in _cols(r):
			if grid[r][c] >= 0 and not seen.has(Vector2i(r, c)):
				falling.append({
					"pos": _cell_pos(r, c),
					"vel": Vector2(randf_range(-120.0, 120.0), randf_range(-300.0, -100.0)),
					"color": _board_value(r, c),
				})
				mega.erase(Vector2i(r, c))
				power.erase(Vector2i(r, c))
				bombs.erase(Vector2i(r, c))
				paints.erase(Vector2i(r, c))
				slow.erase(Vector2i(r, c))
				grid[r][c] = -1
				gained += 20 + extra
	return gained


## The roof drops one row: every ball moves down one row and a fresh random row appears
## at the top. The stagger parity flips so the alternating layout stays consistent.
func _descend_interval() -> int:
	return DESCEND_EVERY + slow.size()


func _descend() -> void:
	stagger = 1 - stagger
	for r in range(ROWS - 1, 0, -1):
		grid[r] = grid[r - 1].duplicate()
	var top := []
	top.resize(_cols(0))
	for c in top.size():
		top[c] = randi() % COLORS.size()
	grid[0] = top
	var moved := {}
	for cell in mega:
		moved[Vector2i(cell.x + 1, cell.y)] = true
	mega = moved
	var moved_paints := {}
	for cell in paints:
		moved_paints[Vector2i(cell.x + 1, cell.y)] = true
	paints = moved_paints
	var moved_bombs := {}
	for cell in bombs:
		moved_bombs[Vector2i(cell.x + 1, cell.y)] = bombs[cell]
	bombs = moved_bombs
	var moved_power := {}
	for cell in power:
		moved_power[Vector2i(cell.x + 1, cell.y)] = true
	power = moved_power
	var moved_slow := {}
	for cell in slow:
		moved_slow[Vector2i(cell.x + 1, cell.y)] = true
	slow = moved_slow
	shift_anim = DY
	for r in range(LOSE_ROW, ROWS):
		for c in _cols(r):
			if grid[r][c] >= 0:
				state = State.OVER
				return


func _advance_queue() -> void:
	queue.pop_front()
	queue.append(_draw_next_ball())


func _update_effects(delta: float) -> void:
	for p in popups:
		p.t += delta
	popups = popups.filter(func(p): return p.t < 1.4)
	shift_anim = maxf(shift_anim - delta * 500.0, 0.0)
	for f in falling:
		f.vel.y += 2600.0 * delta
		f.pos += f.vel * delta
	falling = falling.filter(func(f): return f.pos.y < 1500.0)
	for p in popping:
		p.t += delta * 4.0
	popping = popping.filter(func(p): return p.t < 1.0)


# ---------------------------------------------------------------- drawing

func _draw_ball(pos: Vector2, value: int, radius: float = R, alpha: float = 1.0, label: String = "") -> void:
	var is_mega := (value & MEGA_FLAG) != 0
	var color := value & COLOR_MASK
	var is_slow := (value & SLOW_FLAG) != 0
	var is_power := (value & POWER_FLAG) != 0
	var is_bomb := (value & BOMB_FLAG) != 0
	var is_paint := (value & PAINT_FLAG) != 0
	if color == MEGA:
		color = 0
		is_mega = true
	elif color == SLOW:
		color = 3
		is_slow = true
	elif color == POWER:
		color = 1
		is_power = true
	elif color == PAINT:
		color = 0
		is_paint = true
	elif color == BOMB:
		color = 2
		is_bomb = true
		label = str(BOMB_TURNS)
	if color == RAINBOW:
		for i in 4:
			var pts := PackedVector2Array([pos])
			for k in 9:
				var a := (i + k / 8.0) * TAU / 4.0 - PI / 2.0
				pts.append(pos + Vector2(cos(a), sin(a)) * (radius - 1.0))
			var qc: Color = COLORS[i]
			qc.a = alpha
			draw_colored_polygon(pts, qc)
	else:
		var col: Color = COLORS[color]
		col.a = alpha
		draw_circle(pos, radius - 1.0, col)
	if is_paint:
		var pc := Color(0.9, 0.35, 0.95, alpha)
		draw_arc(pos, radius - 3.0, 0.0, TAU, 32, pc, 4.0)
		for d in [Vector2(-0.35, -0.2), Vector2(0.3, -0.35), Vector2(0.05, 0.4)]:
			draw_circle(pos + d * radius, radius * 0.2, Color(1, 1, 1, alpha))
		draw_circle(pos + Vector2(0.4, 0.25) * radius, radius * 0.12, pc)
	if is_bomb:
		draw_arc(pos, radius - 3.0, 0.0, TAU, 32, Color(0.05, 0.05, 0.08, alpha), 6.0)
		draw_line(pos + Vector2(radius * 0.5, -radius * 0.75), pos + Vector2(radius * 0.85, -radius * 1.0), Color(0.8, 0.8, 0.8, alpha), 3.0)
		draw_circle(pos + Vector2(radius * 0.88, -radius * 1.02), radius * 0.12, Color(1.0, 0.6, 0.1, alpha))
		draw_circle(pos, radius * 0.5, Color(0.05, 0.05, 0.08, 0.75 * alpha))
		if label != "":
			draw_string(ThemeDB.fallback_font, pos + Vector2(-radius, radius * 0.38), label, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, int(radius * 1.0), Color(1, 1, 1, alpha))
	if is_power:
		var bolt := PackedVector2Array([
			pos + Vector2(radius * 0.15, -radius * 0.7), pos + Vector2(-radius * 0.35, radius * 0.05),
			pos + Vector2(radius * 0.05, radius * 0.05), pos + Vector2(-radius * 0.15, radius * 0.7)])
		draw_arc(pos, radius - 3.0, 0.0, TAU, 32, Color(1.0, 0.45, 0.1, alpha), 4.0)
		draw_polyline(bolt, Color(1, 1, 1, alpha), 5.0)
	if is_slow:
		var ice := Color(0.7, 0.95, 1.0, alpha)
		draw_arc(pos, radius - 3.0, 0.0, TAU, 32, ice, 4.0)
		draw_line(pos, pos + Vector2(0, -radius * 0.5), Color(1, 1, 1, alpha), 3.0)
		draw_line(pos, pos + Vector2(radius * 0.35, 0), Color(1, 1, 1, alpha), 3.0)
	if is_mega:
		var gold := Color(1.0, 0.85, 0.2, alpha)
		draw_arc(pos, radius - 3.0, 0.0, TAU, 32, gold, 4.0)
		var star := PackedVector2Array()
		for i in 11:
			var a := i * TAU / 10.0 - PI / 2.0
			var rr := radius * (0.55 if i % 2 == 0 else 0.22)
			star.append(pos + Vector2(cos(a), sin(a)) * rr)
		draw_polyline(star, Color(1, 1, 1, alpha), 3.0)
	var hi := Color(1, 1, 1, 0.35 * alpha)
	draw_circle(pos + Vector2(-radius * 0.3, -radius * 0.3), radius * 0.25, hi)
	draw_arc(pos, radius - 1.0, 0.0, TAU, 32, Color(0, 0, 0, 0.25 * alpha), 2.0)


func _draw() -> void:
	draw_rect(Rect2(-200, -200, 1120, 1700), Color("1b1f33"))
	draw_rect(Rect2(GRID_X, ROOF_Y - 10, 16.0 * R, 10), Color("5b6390"))
	draw_rect(Rect2(GRID_X - 6, ROOF_Y - 10, 6, 1100), Color("5b6390"))
	draw_rect(Rect2(GRID_X + 16.0 * R, ROOF_Y - 10, 6, 1100), Color("5b6390"))

	var lose_y := ROOF_Y + LOSE_ROW * DY
	draw_line(Vector2(GRID_X, lose_y), Vector2(GRID_X + 16.0 * R, lose_y), Color(1, 0.3, 0.3, 0.35), 3.0)

	for r in ROWS:
		for c in _cols(r):
			if grid[r][c] >= 0:
				_draw_ball(_cell_pos(r, c) - Vector2(0, shift_anim), _board_value(r, c), R, 1.0, str(bombs.get(Vector2i(r, c), "")))

	for p in popping:
		_draw_ball(p.pos, p.color, R * (1.0 + p.t * 0.5), 1.0 - p.t)
	for f in falling:
		_draw_ball(f.pos, f.color)

	if state == State.AIM:
		_draw_aim()
	if state == State.FLYING:
		_draw_ball(proj_pos, proj_color)

	# cannon
	var dir := Vector2(sin(angle), -cos(angle))
	draw_line(CANNON, CANNON + dir * 90.0, Color("9aa3d6"), 26.0)
	draw_circle(CANNON, 52.0, Color("39406b"))
	if state != State.FLYING and state != State.OVER:
		_draw_ball(CANNON, queue[0])
	# next balls
	draw_circle(Vector2(480, 1195), 34.0, Color("39406b"))
	_draw_ball(Vector2(480, 1195), queue[1], 28.0)
	draw_circle(Vector2(560, 1200), 26.0, Color("39406b"))
	_draw_ball(Vector2(560, 1200), queue[2], 20.0)

	var font := ThemeDB.fallback_font
	if bonus > 0:
		draw_string(font, Vector2(320, 56), "Points +%d" % bonus, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1.0, 0.85, 0.2))
	draw_string(font, Vector2(120, 56), "Score %d" % score, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color.WHITE)
	draw_string(font, Vector2(470, 56), "Roof: %d" % maxi(_descend_interval() - shots, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("e8a0a0") if _descend_interval() - shots <= 1 else Color("9aa3d6"))
	draw_string(font, Vector2(GRID_X, 56), "Level %d" % level, HORIZONTAL_ALIGNMENT_RIGHT, 16.0 * R, 30, Color("9aa3d6"))
	for p in popups:
		var a: float = clampf(1.6 - p.t, 0.0, 1.0)
		var at: Vector2 = Vector2(p.pos.x - 200.0, maxf(p.pos.y - 60.0 - p.t * 60.0, 130.0))
		draw_string(font, at, p.text, HORIZONTAL_ALIGNMENT_CENTER, 400.0, 44, Color(1.0, 0.8, 0.2, a))
	if menu_open:
		_draw_inventory(font)
	_draw_menu_button()
	if state == State.OVER:
		draw_rect(Rect2(0, 480, 720, 260), Color(0, 0, 0, 0.7))
		draw_string(font, Vector2(0, 590), "Game Over", HORIZONTAL_ALIGNMENT_CENTER, 720, 80, Color.WHITE)
		draw_string(font, Vector2(0, 670), "Tap to restart", HORIZONTAL_ALIGNMENT_CENTER, 720, 40, Color("9aa3d6"))


func _draw_aim() -> void:
	var p := CANNON
	var d := Vector2(sin(angle), -cos(angle))
	var left := GRID_X + R
	var right := GRID_X + 16.0 * R - R
	var col: Color = Color.WHITE if (queue[0] & COLOR_MASK) == RAINBOW else COLORS[queue[0] & COLOR_MASK]
	col.a = 0.6
	var travelled := 0.0
	for i in 160:
		p += d * 12.0
		travelled += 12.0
		if p.x < left:
			p.x = left + (left - p.x)
			d.x = absf(d.x)
		elif p.x > right:
			p.x = right - (p.x - right)
			d.x = -absf(d.x)
		if _collides(p):
			break
		if i % 2 == 0 and travelled > 70.0:
			draw_circle(p, 4.0, col)


func _draw_menu_button() -> void:
	var c := MENU_BUTTON.get_center()
	draw_circle(c, 44.0, Color("5b6390") if menu_open else Color("39406b"))
	# hamburger icon: three bars
	for i in 3:
		draw_rect(Rect2(c + Vector2(-24, -22 + i * 18), Vector2(48, 9)), Color("c9d0f5"))


func _draw_inventory(font: Font) -> void:
	draw_rect(Rect2(-200, -200, 1120, 1700), Color(0, 0, 0, 0.75))
	var panel := Rect2(50, 200, 620, 760)
	draw_rect(panel, Color("272c4d"))
	draw_rect(panel, Color("5b6390"), false, 4.0)
	draw_string(font, Vector2(panel.position.x, 270), "Bag", HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, 48, Color.WHITE)

	var total := BAG_NORMAL + bag_specials.size()
	var rows := [
		{"name": "Normal", "desc": "A random color", "count": BAG_NORMAL, "icon": -1},
		{"name": "Rainbow", "desc": "Matches the best color", "count": bag_specials.count(RAINBOW), "icon": RAINBOW},
		{"name": "Mega", "desc": "+%d points per ball scored" % MEGA_BONUS, "count": bag_specials.count(MEGA), "icon": MEGA | MEGA_FLAG},
		{"name": "Power", "desc": "A combo it pops in scores x%d" % POWER_MULT, "count": bag_specials.count(POWER), "icon": POWER | POWER_FLAG},
		{"name": "Bomb", "desc": "Explodes in %d shots, chains" % BOMB_TURNS, "count": bag_specials.count(BOMB), "icon": BOMB | BOMB_FLAG},
		{"name": "Paint", "desc": "Repaints neighbors, chains", "count": bag_specials.count(PAINT), "icon": PAINT | PAINT_FLAG},
		{"name": "Slow", "desc": "+1 shot before the roof drops", "count": bag_specials.count(SLOW), "icon": SLOW | SLOW_FLAG},
	]
	var y := 335.0
	for row in rows:
		var ic := Vector2(panel.position.x + 70.0, y)
		if row.icon < 0:
			for i in 4:
				draw_circle(ic + Vector2((i % 2) * 24.0 - 12.0, (i / 2) * 24.0 - 12.0), 12.0, COLORS[i])
		else:
			_draw_ball(ic, row.icon, 32.0)
		draw_string(font, Vector2(panel.position.x + 130.0, y - 4.0), row.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color.WHITE)
		draw_string(font, Vector2(panel.position.x + 130.0, y + 26.0), row.desc, HORIZONTAL_ALIGNMENT_LEFT, 360, 20, Color("9aa3d6"))
		draw_string(font, Vector2(panel.position.x, y - 4.0), "x %d" % row.count, HORIZONTAL_ALIGNMENT_RIGHT, panel.size.x - 30.0, 34, Color.WHITE)
		draw_string(font, Vector2(panel.position.x, y + 26.0), "%d%%" % roundi(100.0 * row.count / total), HORIZONTAL_ALIGNMENT_RIGHT, panel.size.x - 30.0, 20, Color("9aa3d6"))
		y += 72.0
	draw_string(font, Vector2(panel.position.x, 838), "Next special at %d points" % next_special_at, HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, 28, Color("c9d0f5"))
	draw_rect(RESTART_BUTTON, Color("c0453f"))
	draw_rect(RESTART_BUTTON, Color(1, 1, 1, 0.5), false, 3.0)
	draw_string(font, Vector2(RESTART_BUTTON.position.x, RESTART_BUTTON.position.y + 52.0), "Restart", HORIZONTAL_ALIGNMENT_CENTER, RESTART_BUTTON.size.x, 40, Color.WHITE)
