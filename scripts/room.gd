extends Node2D
## ============================================================
##  一个房间：格子、玩家、家具华容道、上下两个世界、Shift 翻转
## ============================================================
##  屏幕上同时画两个世界：
##    上半 = 现实 A（正常方向）
##    下半 = 镜像 B（以中间的缝为镜面，上下倒过来）
##  按 Shift：整块画面旋转 180°，镜像 B 转到上面。
##  永远是“上面那一块”是你现在所在的世界。
##  两个世界共用同一份家具数据，所以在 B 里推动家具，A 里也跟着变。
##  只有在 B（镜像）里家具才能推动；在 A（现实）里推不动。
## ============================================================

signal push_failed(fid: String, world: String, locked: bool)
signal item_interacted(item: Dictionary)
signal mp3_interacted
signal intro_reached
signal flipped(world: String)
signal flip_refused
signal layout_solved
signal selection_changed(text: String)
signal sfx_requested(sfx_name: String)
signal hint_requested(text: String)

const ViewScript = preload("res://scripts/room_view.gd")

const CS := 34          # 放大房间格子，让操作区域占据屏幕中心
const COLS := 20
const ROWS := 10
const GAP := 6.0        # 上下两个世界中间的缝
const NO_PIVOT := Vector2i(-999, -999)

var cfg: Dictionary = {}
var font: Font
var furniture: Array = []      # 每件家具是一个 Dictionary
var items: Array = []
var player := Vector2i(7, 2)   # 玩家是 2×2，这是左上角
var player_draw := Vector2(7, 2)
var player_walking := false
var player_anim_time := 0.0
var player_anim_frame := 0
var facing := Vector2i(0, 1)
var world := "A"               # "A" 现实 / "B" 镜像
var input_enabled := false
var shift_unlocked := false
var item_done := false
var visited_b := false
var selected: Dictionary = {}  # 正在推动的家具；空 = 没选
var highlight := false
var ghost_visible := false
var steps := 0
var intro_done := false
var intro_elapsed := 0.0
var solved_emitted := false
var flipping := false
var move_cooldown := 0.0
var decoration_colliders: Array[Rect2] = []

var pivot_node: Node2D
var view_a: Node2D
var view_b: Node2D


# ------------------------------------------------------------
#  初始化
# ------------------------------------------------------------
func setup(config: Dictionary, can_shift: bool) -> void:
	cfg = config
	shift_unlocked = can_shift
	player = cfg.get("start", Vector2i(7, 2))
	player_draw = Vector2(player)
	for f in cfg.get("furniture", []):
		var d: Dictionary = f.duplicate(true)
		if not d.get("is_mp3", false):
			d["locked_until_item"] = false
			if d.get("movable", false):
				if not d.has("axes") or String(d["axes"]).is_empty():
					d["axes"] = "xy"
				if not d.has("move_offsets"):
					d["move_offsets"] = _default_move_offsets(d)
				var in_bounds_offsets: Array = []
				for move_offset in d["move_offsets"]:
					var destination := _shift_cells(d["cells"], move_offset)
					var fits := true
					for cell in destination:
						if not in_bounds(cell):
							fits = false
							break
					if fits:
						in_bounds_offsets.append(move_offset)
				d["move_offsets"] = in_bounds_offsets
				d["move_slot"] = 0
				d["move_offset"] = Vector2i.ZERO
				d["correct_slot"] = int(d.get("correct_slot", 1))
		d["start_cells"] = d["cells"].duplicate()
		d["pivot"] = d.get("pivot", NO_PIVOT)
		d["start_pivot"] = d["pivot"]
		d["rot"] = 0
		d["offset"] = Vector2.ZERO
		d["shake"] = 0.0
		d["flash"] = 0.0
		d["at_target"] = false
		d["first_trigger_fired"] = false
		d["first_trigger_glow"] = false
		d["rotation_used_positions"] = {}
		d["locked"] = d.get("locked_until_item", false)
		furniture.append(d)
	for it in cfg.get("items", []):
		var d2: Dictionary = it.duplicate(true)
		d2["revealed"] = false
		d2["covered"] = true
		d2["done"] = false
		items.append(d2)
	_build_decoration_colliders()
	_build_views()
	_update_reveals(false)
	if not is_mirror():
		intro_done = true


func _build_decoration_colliders() -> void:
	decoration_colliders.clear()
	if not cfg.get("ending", false):
		return
	for decoration in cfg.get("decorations", []):
		var decoration_cells_bounds := _cells_bounds(decoration.get("cells", []))
		var offset: Vector2 = decoration.get("offset", Vector2.ZERO)
		var art_bounds := Rect2((decoration_cells_bounds.position + offset) * CS, decoration_cells_bounds.size * CS)
		_add_texture_collider(String(decoration.get("texture", "")), art_bounds, float(decoration.get("scale", 1.0)), 0.5)
	for item in cfg.get("items", []):
		if String(item.get("id", "")) != "mp3":
			continue
		var item_cells_bounds := _cells_bounds(item.get("cells", []))
		var item_bounds := Rect2(item_cells_bounds.position * CS + Vector2(3, 3), item_cells_bounds.size * CS - Vector2(6, 6))
		item_bounds.position.y -= CS * 0.5
		_add_texture_collider(String(item.get("texture", "")), item_bounds, float(item.get("texture_scale", 1.0)) * 0.7)


func _cells_bounds(cells: Array) -> Rect2:
	if cells.is_empty():
		return Rect2()
	var min_x := COLS
	var min_y := ROWS
	var max_x := -1
	var max_y := -1
	for cell in cells:
		min_x = mini(min_x, cell.x)
		min_y = mini(min_y, cell.y)
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	return Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x + 1, max_y - min_y + 1))


func _add_texture_collider(texture_path: String, bounds: Rect2, scale_factor: float, collision_scale: float = 1.0) -> void:
	if texture_path.is_empty() or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var texture := load(texture_path) as Texture2D
	if texture == null:
		return
	var texture_size := Vector2(texture.get_size())
	var fit_scale := minf(bounds.size.x / texture_size.x, bounds.size.y / texture_size.y) * scale_factor
	var fitted_size := texture_size * fit_scale
	var fitted_position := bounds.position + (bounds.size - fitted_size) * 0.5
	var visible_pixels := Rect2(Vector2.ZERO, texture_size)
	var image := texture.get_image()
	if image != null:
		var used := image.get_used_rect()
		if used.size.x <= 0 or used.size.y <= 0:
			return
		visible_pixels = Rect2(Vector2(used.position), Vector2(used.size))
	if visible_pixels.size.x <= 0.0 or visible_pixels.size.y <= 0.0:
		return
	var visible_bounds := Rect2(fitted_position + visible_pixels.position * fit_scale, visible_pixels.size * fit_scale)
	var collision_size := visible_bounds.size * collision_scale
	visible_bounds = Rect2(visible_bounds.get_center() - collision_size * 0.5, collision_size)
	decoration_colliders.append(Rect2(visible_bounds.position / float(CS), visible_bounds.size / float(CS)))


func _player_overlaps_decoration(p: Vector2i) -> bool:
	var player_bounds := Rect2(Vector2(p), Vector2(2, 2))
	for collider in decoration_colliders:
		if player_bounds.intersects(collider):
			return true
	return false

func is_mirror() -> bool:
	return cfg.get("mirror", true)


func _default_move_offsets(f: Dictionary) -> Array:
	var min_x := COLS
	var min_y := ROWS
	var max_x := 0
	var max_y := 0
	for cell in f["cells"]:
		min_x = mini(min_x, cell.x)
		min_y = mini(min_y, cell.y)
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	var axes: String = f.get("axes", "xy")
	var candidates := ["x", "y"] if axes == "xy" else [axes]
	for axis in candidates:
		var min_pos := min_x if axis == "x" else min_y
		var max_pos := max_x if axis == "x" else max_y
		var limit := COLS if axis == "x" else ROWS
		var positive := limit - 1 - max_pos
		var negative := min_pos
		var pair: Array = []
		if positive >= 2:
			pair = [1, 2]
		elif negative >= 2:
			pair = [-1, -2]
		elif positive >= 1 and negative >= 1:
			pair = [-1, 1]
		if not pair.is_empty():
			return [Vector2i(pair[0], 0), Vector2i(pair[1], 0)] if axis == "x" else [Vector2i(0, pair[0]), Vector2i(0, pair[1])]
	return [Vector2i(1, 0), Vector2i(0, 1)]


func _build_views() -> void:
	pivot_node = Node2D.new()
	add_child(pivot_node)
	var w := COLS * CS
	var h := ROWS * CS
	view_a = ViewScript.new()
	view_a.room = self
	view_a.world = "A"
	pivot_node.add_child(view_a)
	if is_mirror():
		view_a.position = Vector2(-w / 2.0, -h - GAP / 2.0)
		view_b = ViewScript.new()
		view_b.room = self
		view_b.world = "B"
		# 镜像：以中间的缝为镜面，上下翻转
		view_b.position = Vector2(-w / 2.0, h + GAP / 2.0)
		view_b.scale = Vector2(1, -1)
		pivot_node.add_child(view_b)
	else:
		view_a.position = Vector2(-w / 2.0, -h / 2.0)


# ------------------------------------------------------------
#  每帧
# ------------------------------------------------------------
func _process(delta: float) -> void:
	var k := clampf(delta * 12.0, 0.0, 1.0)
	player_draw = player_draw.lerp(Vector2(player), k)
	for f in furniture:
		f["offset"] = (f["offset"] as Vector2).lerp(Vector2.ZERO, k)
		f["shake"] = maxf(0.0, f["shake"] - delta * 3.0)
		f["flash"] = maxf(0.0, f["flash"] - delta * 2.5)
	var player_input_dir := _read_dir()
	var can_player_move := input_enabled and not flipping and selected.is_empty()
	if can_player_move and player_input_dir != Vector2i.ZERO:
		facing = _screen_to_grid(player_input_dir)
	player_walking = can_player_move and player_input_dir != Vector2i.ZERO
	if player_walking:
		player_anim_time += delta
		player_anim_frame = int(floor(player_anim_time * 8.0)) % 4
	else:
		player_anim_time = 0.0
		player_anim_frame = 0
	highlight = Input.is_action_pressed("highlight")
	view_a.queue_redraw()
	if view_b:
		view_b.queue_redraw()

	if not input_enabled or flipping:
		return
	if not intro_done and cfg.has("intro_delay_seconds"):
		intro_elapsed += delta
		if intro_elapsed >= float(cfg.get("intro_delay_seconds", 10.0)):
			intro_done = true
			input_enabled = false
			intro_reached.emit()
			return
	var dir := player_input_dir
	if dir == Vector2i.ZERO:
		move_cooldown = 0.0
		return
	move_cooldown -= delta
	if move_cooldown > 0.0:
		return
	var g := _screen_to_grid(dir)
	if selected.is_empty():
		move_cooldown = 0.15
		_move_player(g)
	else:
		move_cooldown = 0.17
		_move_furniture(selected, g)


func _read_dir() -> Vector2i:
	if Input.is_action_pressed("move_up"):
		return Vector2i(0, -1)
	if Input.is_action_pressed("move_down"):
		return Vector2i(0, 1)
	if Input.is_action_pressed("move_left"):
		return Vector2i(-1, 0)
	if Input.is_action_pressed("move_right"):
		return Vector2i(1, 0)
	return Vector2i.ZERO


## 屏幕方向 → 格子方向。
## 在 B 里时画面整体转了 180°，B 本身又是上下镜像的，
## 合起来等于左右镜像：所以左右要反过来，上下不变。
func _screen_to_grid(dir: Vector2i) -> Vector2i:
	if world == "B":
		return Vector2i(-dir.x, dir.y)
	return dir


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or flipping:
		return
	if event.is_action_pressed("flip"):
		_try_flip()
	elif event.is_action_pressed("interact"):
		_on_interact()
	elif event.is_action_pressed("rotate"):
		if not selected.is_empty():
			_try_rotate(selected)
	elif event.is_action_pressed("cancel"):
		_deselect()
	elif event.is_action_pressed("reset"):
		reset_layout()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_click()


# ------------------------------------------------------------
#  格子工具
# ------------------------------------------------------------
func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLS and c.y < ROWS


func player_cells(p: Vector2i = player) -> Array:
	return [p, p + Vector2i(1, 0), p + Vector2i(0, 1), p + Vector2i(1, 1)]


## 被家具占用的格子：{格子: 家具}
func occupied(exclude = null) -> Dictionary:
	var occ := {}
	for f in furniture:
		if exclude != null and is_same(f, exclude):
			continue
		for c in f["cells"]:
			occ[c] = f
	var door_stub := {"id": "door", "name": "门口", "is_door": true, "movable": false}
	for c in cfg.get("door", []):
		occ[c] = door_stub
	return occ


func _cells_free_for_furniture(cells: Array, f: Dictionary) -> bool:
	var occ := occupied(f)
	var pc := player_cells()
	for c in cells:
		if not in_bounds(c):
			return false
		if occ.has(c):
			return false
		if c in pc:
			return false
	return true


func _shift_cells(cells: Array, d: Vector2i) -> Array:
	var out: Array = []
	for c in cells:
		out.append(c + d)
	return out


## 绕格子点 pivot 旋转 90°。dir = 1 顺时针，-1 逆时针（屏幕坐标，y 向下）
func _rotate_cells(cells: Array, pivot: Vector2i, dir: int) -> Array:
	var out: Array = []
	var p := Vector2(pivot)
	for c in cells:
		var d := Vector2(c) + Vector2(0.5, 0.5) - p
		var nd: Vector2
		if dir == 1:
			nd = Vector2(-d.y, d.x)
		else:
			nd = Vector2(d.y, -d.x)
		var nc := p + nd - Vector2(0.5, 0.5)
		out.append(Vector2i(roundi(nc.x), roundi(nc.y)))
	return out


static func same_cells(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	var s := {}
	for c in b:
		s[c] = true
	for c in a:
		if not s.has(c):
			return false
	return true


# ------------------------------------------------------------
#  玩家移动
# ------------------------------------------------------------
func _move_player(g: Vector2i) -> void:
	facing = g
	var np := player + g
	var occ := occupied()
	for c in player_cells(np):
		if not in_bounds(c) or occ.has(c):
			return
	if _player_overlaps_decoration(np):
		return
	player = np
	steps += 1
	sfx_requested.emit("step")
	_check_intro()


func _check_intro() -> void:
	if intro_done or cfg.has("intro_delay_seconds"):
		return
	if steps < int(cfg.get("intro_after_steps", 0)):
		return
	var zone: Array = cfg.get("intro_zone", [])
	if not zone.is_empty():
		var inside := false
		for c in player_cells():
			if c in zone:
				inside = true
				break
		if not inside:
			return
	intro_done = true
	intro_reached.emit()


# ------------------------------------------------------------
#  交互（E / 空格）
# ------------------------------------------------------------
func _on_interact() -> void:
	if not selected.is_empty():
		return
	var it := _nearby_item()
	if not it.is_empty():
		item_interacted.emit(it)
		return
	var f := _nearby_furniture()
	if f.is_empty():
		return
	_touch_furniture(f)


func _touch_furniture(f: Dictionary) -> void:
	if f.get("is_mp3", false):
		mp3_interacted.emit()
		return
	if world == "A" or not f.get("movable", false) or f["locked"]:
		f["shake"] = 1.0
		sfx_requested.emit("bump")
		push_failed.emit(f["id"], world, f["locked"] and world == "B")
		return
	_select(f)


## 玩家四条边外面一圈的格子（先看面朝的方向）
func _touch_cells() -> Array:
	var front: Array = []
	var rest: Array = []
	for i in range(2):
		var up := player + Vector2i(i, -1)
		var down := player + Vector2i(i, 2)
		var left := player + Vector2i(-1, i)
		var right := player + Vector2i(2, i)
		(front if facing == Vector2i(0, -1) else rest).append(up)
		(front if facing == Vector2i(0, 1) else rest).append(down)
		(front if facing == Vector2i(-1, 0) else rest).append(left)
		(front if facing == Vector2i(1, 0) else rest).append(right)
	return front + rest


func _nearby_item() -> Dictionary:
	var near := _touch_cells() + player_cells()
	for it in items:
		if it["done"] or it["covered"]:
			continue
		var interaction_cells: Array = it.get("interaction_cells", it["cells"])
		for c in interaction_cells:
			if c in near:
				return it
	return {}


func _nearby_furniture() -> Dictionary:
	var occ := occupied()
	for c in _touch_cells():
		if occ.has(c) and not occ[c].get("is_door", false):
			return occ[c]
	return {}


func _on_click() -> void:
	var c := _mouse_cell()
	if c == NO_PIVOT:
		return
	var occ := occupied()
	if occ.has(c):
		var f: Dictionary = occ[c]
		if f.get("is_door", false):
			return
		if not selected.is_empty() and is_same(f, selected):
			return
		_touch_furniture(f)


func pointer_over_game_window() -> bool:
	var view_bounds := Rect2(Vector2.ZERO, Vector2(COLS * CS, ROWS * CS))
	for v in [view_a, view_b]:
		if v != null and view_bounds.has_point(v.get_local_mouse_position()):
			return true
	return false


## 鼠标点在哪个格子上（两个世界都能点，画面翻转后也对）
func _mouse_cell() -> Vector2i:
	for v in [view_a, view_b]:
		if v == null:
			continue
		var p: Vector2 = v.get_local_mouse_position()
		var c := Vector2i(floori(p.x / CS), floori(p.y / CS))
		if in_bounds(c):
			return c
	return NO_PIVOT


func _select(f: Dictionary) -> void:
	selected = f
	sfx_requested.emit("select")
	var txt := ""
	if Language.is_english():
		var furniture_name := Language.translate(String(f["name"])).replace("\n", " ")
		txt = "Moving %s: use WASD to choose a stopping point; Esc to stop." % furniture_name
		if f.get("step_movement", false):
			txt = "Moving the desk: use WASD to move one tile; press R to rotate once at each position; Esc to stop."
		elif f["pivot"] != NO_PIVOT and not (f.get("rot_points", []) as Array).is_empty():
			txt += " Press R to rotate."
	else:
		txt = "正在移动：%s，WASD 切换停靠位置，Esc 退出" % String(f["name"]).replace("\n", "")
		if f.get("step_movement", false):
			txt = "正在移动：书桌，WASD 四向单格平移，R 每个位置旋转一次，Esc 退出"
		elif f["pivot"] != NO_PIVOT and not (f.get("rot_points", []) as Array).is_empty():
			txt += "，R 旋转"
	selection_changed.emit(txt)


func _deselect() -> void:
	if selected.is_empty():
		return
	selected = {}
	selection_changed.emit("")


# ------------------------------------------------------------
#  推动 / 旋转家具（只在镜像 B 里）
# ------------------------------------------------------------
func _move_furniture(f: Dictionary, g: Vector2i) -> void:
	var axes: String = f.get("axes", "")
	if (g.x != 0 and not axes.contains("x")) or (g.y != 0 and not axes.contains("y")):
		f["shake"] = 0.6
		sfx_requested.emit("bump")
		var push_direction := "左右" if axes == "x" else "上下"
		var push_hint := "这件家具只能%s推" % push_direction
		if Language.is_english():
			push_hint = "This furniture can only be pushed " + ("left or right." if axes == "x" else "up or down.")
		hint_requested.emit(push_hint)
		return
	if f.get("step_movement", false):
		var step_destination := _shift_cells(f["cells"], g)
		if not _cells_free_for_furniture(step_destination, f):
			f["shake"] = 0.6
			sfx_requested.emit("bump")
			hint_requested.emit("前方被挡住，书桌无法平移")
			return
		f["cells"] = step_destination
		if f["pivot"] != NO_PIVOT:
			f["pivot"] = f["pivot"] + g
		f["move_offset"] = f.get("move_offset", Vector2i.ZERO) + g
		f["offset"] = -Vector2(g)
		sfx_requested.emit("push")
		_after_layout_change()
		return
	var slots: Array = [Vector2i.ZERO]
	slots.append_array(f["move_offsets"])
	var current_offset: Vector2i = f["move_offset"]
	var target_slot := -1
	var best_distance := 1e9
	for i in range(slots.size()):
		var delta: Vector2i = slots[i] - current_offset
		if delta == Vector2i.ZERO:
			continue
		var moves_with_input := (g.x != 0 and delta.x * g.x > 0) or (g.y != 0 and delta.y * g.y > 0)
		if not moves_with_input:
			continue
		var destination := _shift_cells(f["cells"], delta)
		if not _cells_free_for_furniture(destination, f):
			continue
		var distance := absf(float(delta.x if g.x != 0 else delta.y))
		if distance < best_distance:
			best_distance = distance
			target_slot = i
	if target_slot == -1:
		hint_requested.emit("这个方向没有可停靠的位置")
		return
	var next_offset: Vector2i = slots[target_slot]
	var move_delta := next_offset - current_offset
	var new_cells := _shift_cells(f["cells"], move_delta)
	f["cells"] = new_cells
	if f["pivot"] != NO_PIVOT:
		f["pivot"] = f["pivot"] + move_delta
	f["move_offset"] = next_offset
	f["move_slot"] = target_slot
	f["offset"] = -Vector2(move_delta)
	sfx_requested.emit("push")
	_after_layout_change()


func _try_rotate(f: Dictionary) -> void:
	var pts: Array = f.get("rot_points", [])
	var step_movement: bool = f.get("step_movement", false)
	var rotation_position: Vector2i = f.get("move_offset", Vector2i.ZERO)
	var rotation_used: Dictionary = f.get("rotation_used_positions", {})
	if f["pivot"] == NO_PIVOT or (not step_movement and pts.is_empty()):
		hint_requested.emit("这件家具不能旋转")
		return
	if step_movement and rotation_used.has(rotation_position):
		hint_requested.emit("书桌在这个位置已经旋转过一次")
		return
	if not step_movement and not (f["pivot"] in pts):
		f["shake"] = 0.6
		hint_requested.emit("先移动家具到可旋转的位置")
		return
	var dir: int = f.get("rot_dir", 1)
	if not step_movement and f["rot"] == 1:
		dir = -dir
	var new_cells := _rotate_cells(f["cells"], f["pivot"], dir)
	if not _cells_free_for_furniture(new_cells, f):
		f["shake"] = 0.8
		sfx_requested.emit("bump")
		hint_requested.emit("转不过去，有东西挡着")
		return
	f["cells"] = new_cells
	if step_movement:
		rotation_used[rotation_position] = true
		f["rotation_used_positions"] = rotation_used
		f["rot"] = 1
	else:
		f["rot"] = 1 - int(f["rot"])
	f["flash"] = 1.0
	sfx_requested.emit("rotate")
	_after_layout_change()


func reset_layout() -> void:
	_deselect()
	for f in furniture:
		f["cells"] = (f["start_cells"] as Array).duplicate()
		f["pivot"] = f["start_pivot"]
		f["rot"] = 0
		f["flash"] = 1.0
		f["offset"] = Vector2.ZERO
		f["at_target"] = false
		f["first_trigger_fired"] = false
		f["first_trigger_glow"] = false
		(f["rotation_used_positions"] as Dictionary).clear()
		if f.has("move_slot"):
			f["move_slot"] = 0
			f["move_offset"] = Vector2i.ZERO
	var occ := occupied()
	for c in player_cells():
		if occ.has(c):
			player = cfg.get("start", Vector2i(7, 2))
			player_draw = Vector2(player)
			break
	_update_reveals(false)
	hint_requested.emit("家具已复位")


func _after_layout_change() -> void:
	for f in furniture:
		var first_trigger: bool = f.has("first_trigger_offset") and f.get("move_offset", Vector2i.ZERO) == f["first_trigger_offset"]
		f["first_trigger_glow"] = first_trigger
		if first_trigger and not f.get("first_trigger_fired", false):
			f["first_trigger_fired"] = true
			f["flash"] = 1.0
			sfx_requested.emit("solved")
		var at_target := _matches_target(f)
		if f.get("targets", []).is_empty() and f.get("move_slot", 0) == f.get("correct_slot", 1):
			at_target = true
		if at_target and not f["at_target"]:
			f["flash"] = 1.0
			sfx_requested.emit("solved")
		f["at_target"] = at_target
	_update_reveals(true)
	var layout_correct: bool = is_solved()
	if not layout_correct:
		solved_emitted = false
	if item_done and not solved_emitted and layout_correct:
		solved_emitted = true
		_deselect()
		layout_solved.emit()


func _matches_target(f: Dictionary) -> bool:
	for target in f.get("targets", []):
		if same_cells(f["cells"], target):
			return true
	return false


func _update_reveals(deselect_on_reveal: bool) -> void:
	var occ := occupied()
	for it in items:
		var covered := false
		for c in it["cells"]:
			if occ.has(c):
				covered = true
				break
		it["covered"] = covered
		if not covered and not it["revealed"]:
			it["revealed"] = true
			if deselect_on_reveal:
				sfx_requested.emit("reveal")
				_deselect()


## 所有可移动家具都有目标，且都摆在目标位置了吗？
func is_solved() -> bool:
	for f in furniture:
		if not f.get("movable", false):
			continue
		var targets: Array = f.get("targets", [])
		if targets.is_empty():
			return false
		var ok := false
		for t in targets:
			if same_cells(f["cells"], t):
				ok = true
				break
		if not ok:
			return false
	return true


## 物品剧情播完后调用：解锁“看完回忆才能动”的家具
func mark_item_done() -> void:
	item_done = true
	for f in furniture:
		f["locked"] = false


func show_targets() -> bool:
	return highlight and item_done and cfg.get("require_layout", false)


# ------------------------------------------------------------
#  Shift 翻转世界
# ------------------------------------------------------------
func _try_flip() -> void:
	if not is_mirror():
		flip_refused.emit()
		return
	if not shift_unlocked:
		return
	_deselect()
	flipping = true
	sfx_requested.emit("flip")
	var tw := create_tween()
	tw.tween_property(pivot_node, "rotation", pivot_node.rotation + PI, 0.7) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	pivot_node.rotation = fmod(pivot_node.rotation, TAU)
	if absf(pivot_node.rotation - TAU) < 0.01:
		pivot_node.rotation = 0.0
	world = "B" if world == "A" else "A"
	flipping = false
	flipped.emit(world)
