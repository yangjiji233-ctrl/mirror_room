extends Node2D
## ============================================================
##  画一个世界（A = 现实 / B = 镜像）
##  现在全部用色块画（和你的格子图一样），以后换成图片也只改这里。
##  B 的上下镜像是 room.gd 用 scale.y = -1 做的，这里不用管。
## ============================================================

var room          # room.gd 实例
var world := "A"
var texture_cache: Dictionary = {}
var styled_texture_cache: Dictionary = {}
var shadow_texture_cache: Dictionary = {}

const FLOOR_A := Color("f7f3ea")
const FLOOR_B := Color("e6e6f8")
const GRID_A := Color(0.92, 0.55, 0.55, 0.35)
const GRID_B := Color(0.55, 0.55, 0.95, 0.35)
const MIRROR_TINT := Color("8f86ff")
const INK := Color("2b2b33")
const PLAYER_COLOR := Color("e35d5d")
const PLAYER_SPRITE_SHEET: Texture2D = preload("res://assets/rooms/common/player_sprite_sheet_clear.png")
const PLAYER_IDLE_REGIONS := [
    Rect2(107, 156, 106, 174), # down
    Rect2(285, 155, 108, 172), # left
    Rect2(476, 154, 105, 180), # up
    Rect2(657, 156, 106, 173), # right
]
const PLAYER_WALK_REGIONS := [
    [
        Rect2(930, 136, 106, 178), Rect2(1107, 136, 103, 161),
        Rect2(1292, 136, 106, 173), Rect2(1460, 136, 108, 176),
    ], # down
    [
        Rect2(953, 729, 65, 182), Rect2(1123, 729, 83, 182),
        Rect2(1303, 729, 92, 182), Rect2(1487, 730, 76, 181),
    ], # left
    [
        Rect2(930, 436, 112, 166), Rect2(1108, 436, 105, 166),
        Rect2(1292, 436, 108, 163), Rect2(1460, 436, 108, 155),
    ], # up
    [
        Rect2(128, 436, 65, 196), Rect2(289, 438, 97, 194),
        Rect2(480, 436, 101, 196), Rect2(667, 436, 99, 196),
    ], # right
]
const PLAYER_WALK_LEFT_SHEET: Texture2D = preload("res://assets/rooms/common/player_walk_left_sheet_clear.png")
const PLAYER_WALK_LEFT_REGIONS := [
    Rect2(1516, 436, 65, 196), Rect2(1323, 438, 97, 194),
    Rect2(1128, 436, 101, 196), Rect2(943, 436, 99, 196),
]
const PLAYER_WALK_REFERENCE_HEIGHTS := [178.0, 182.0, 166.0, 196.0]
const DOOR_COLOR := Color("7a7a7a")
const ITEM_GLOW := Color("ffd34d")


const SELECT_COLOR := Color("ffcc00")
const SHADOW_MAX_EDGE := 256
const SHADOW_PADDING := 7
const SHADOW_KERNEL := [1.0, 4.0, 6.0, 4.0, 1.0]


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _draw() -> void:
	if room == null:
		return
	var cs: float = room.CS
	var w: float = room.COLS * cs
	var h: float = room.ROWS * cs
	var is_b := world == "B"
	var active: bool = room.world == world

	# 地板 + 网格
	var floor_texture := _get_texture(String(room.cfg.get("floor_texture", "")))
	if floor_texture != null:
		draw_texture_rect(floor_texture, Rect2(0, 0, w, h), bool(room.cfg.get("floor_texture_tile", true)))
	else:
		draw_rect(Rect2(0, 0, w, h), FLOOR_B if is_b else FLOOR_A)
	if not room.cfg.get("hide_grid", false):
		var gc := GRID_B if is_b else GRID_A
		for i in range(room.COLS + 1):
			draw_line(Vector2(i * cs, 0), Vector2(i * cs, h), gc, 1.0)
		for j in range(room.ROWS + 1):
			draw_line(Vector2(0, j * cs), Vector2(w, j * cs), gc, 1.0)
	for decoration in room.cfg.get("decorations", []):
		var decoration_texture := _get_room_art_texture(String(decoration.get("texture", "")))
		if decoration_texture != null:
			var decoration_rect := _cells_rect(decoration.get("cells", []))
			var decoration_offset: Vector2 = decoration.get("offset", Vector2.ZERO)
			var decoration_bounds := Rect2((decoration_rect.position + decoration_offset) * cs, decoration_rect.size * cs)
			var decoration_scale := float(decoration.get("scale", 1.0))
			_draw_texture_fit_shadow(decoration_texture, decoration_bounds, decoration_scale)
			_draw_texture_fit(decoration_texture, decoration_bounds, decoration_scale)
	# 门的占位仍用于碰撞；显示使用首尾房间的原始门素材。
	var door: Array = room.cfg.get("door", [])
	if not door.is_empty() and not room.cfg.get("door_in_floor_texture", false):
		var r := _cells_rect(door)
		var door_texture := _get_texture("res://assets/rooms/common/door.png")
		if door_texture != null:
			var door_size := Vector2(door_texture.get_size()) * (cs / 30.0)
			var door_position := Vector2(r.get_center().x * cs - door_size.x * 0.5, h - door_size.y)
			_draw_texture_rect_shadow(door_texture, Rect2(door_position, door_size))
			draw_texture_rect(door_texture, Rect2(door_position, door_size), false)
		else:
			draw_rect(Rect2(r.position * cs, r.size * cs), DOOR_COLOR)
			_text(r.get_center() * cs, Language.translate("门"), 13, Color.WHITE)

	# 物品（只在它所属的世界里出现）
	for it in room.items:
		if it.get("world", "B") != world or it["covered"]:
			continue
		var r2 := _cells_rect(it["cells"])
		var rr := Rect2(r2.position * cs + Vector2(3, 3), r2.size * cs - Vector2(6, 6))
		if String(it.get("id", "")) == "mp3" and String(room.cfg.get("id", "")) == "real":
			rr = Rect2(rr.position - Vector2(0, cs * 0.5), rr.size)
		if String(it.get("id", "")) == "uniform":
			rr = Rect2(r2.position * cs, r2.size * cs)
		var item_texture := _get_room_art_texture(String(it.get("texture", "")))
		var mp3_pulse := 0.0
		if room.cfg.get("id", "") == "real" and room.cfg.get("mp3_blink", false) and it.get("id", "") == "mp3" and not it.get("done", false):
			mp3_pulse = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 200.0)
		var item_modulate := Color.WHITE.lerp(Color("ffd45d"), mp3_pulse * 0.76)
		item_modulate.a = (0.72 + 0.28 * mp3_pulse) if not it["done"] else 0.45
		var item_scale := float(it.get("texture_scale", 1.0))
		if String(it.get("id", "")) == "mp3":
			item_scale *= 0.7
			item_scale *= 1.0 + mp3_pulse * 0.035
		if item_texture != null:
			if mp3_pulse > 0.0 and String(it.get("id", "")) == "mp3":
				var glow_radius := maxf(rr.size.x, rr.size.y) * 0.62
				var glow_strength := 0.08 + mp3_pulse * 0.24
				var glow_center := rr.get_center()
				for layer in range(12):
					var falloff := float(layer) / 11.0
					var layer_radius := glow_radius * (1.35 - falloff * 0.9)
					var layer_alpha := glow_strength / 12.0
					draw_circle(glow_center, layer_radius, Color(1.0, 0.72, 0.22, layer_alpha))
			_draw_texture_fit_shadow(item_texture, rr, item_scale)
			_draw_texture_fit(item_texture, rr, item_scale, item_modulate)
		else:
			var col: Color = it["color"]
			col.a = 0.45 if it["done"] else 1.0
			_draw_fallback_shadow(rr)
			draw_rect(rr, col)
		if item_texture == null:
			_text(rr.get_center(), Language.translate(String(it["name"])), 12, INK)
	# 家具
	for f in room.furniture:
		_draw_furniture(f, cs, is_b)
	# MP3 与床头柜是分开的固定物体：播放器图片单独画在桌面上。
	for f in room.furniture:
		if not f.get("is_mp3", false):
			continue
		var mp3_texture := _get_room_art_texture(String(f.get("mp3_texture", "")))
		if mp3_texture == null:
			continue
		var table_rect := _cells_rect(f["cells"])
		var table_size := table_rect.size * cs
		var art_resolution_scale := float(f.get("mp3_texture_resolution_scale", 1.0))
		var base_mp3_size := Vector2(mp3_texture.get_size()) * (cs / 30.0) / art_resolution_scale
		var base_mp3_position := table_rect.position * cs + Vector2(table_size.x * 0.2, table_size.y * 0.06)
		var mp3_size := base_mp3_size * 1.8 * 0.7
		var mp3_center := table_rect.position * cs + table_size * 0.5
		mp3_center.x = clampf(mp3_center.x, table_rect.position.x * cs + mp3_size.x * 0.5, table_rect.end.x * cs - mp3_size.x * 0.5)
		mp3_center.y = clampf(mp3_center.y, table_rect.position.y * cs + mp3_size.y * 0.5, table_rect.end.y * cs - mp3_size.y * 0.5)
		var mp3_area := Rect2(mp3_center - mp3_size * 0.5, mp3_size)
		_draw_texture_fit_shadow(mp3_texture, mp3_area)
		_draw_texture_fit(mp3_texture, mp3_area)
	# 十七岁的他（幽灵，只在镜像里）
	if is_b and room.ghost_visible:
		var gp := Vector2(12, 7) * cs
		var body := Rect2(gp + Vector2(6, 14), Vector2(cs * 2 - 12, cs * 2 - 16))
		draw_rect(body, Color(0.55, 0.65, 0.95, 0.55))
		draw_circle(gp + Vector2(cs, 12), 9.0, Color(0.55, 0.65, 0.95, 0.7))
		_text(gp + Vector2(cs, cs * 2 + 10), Language.translate("十七岁的他"), 12, Color("4b4bb3"))

	var pr := Rect2(room.player_draw * cs + Vector2(2, 2), Vector2(cs * 2 - 4, cs * 2 - 4))
	var direction_index := _player_direction_index(room.facing)
	var frame_region: Rect2 = PLAYER_IDLE_REGIONS[direction_index]
	var player_texture: Texture2D = PLAYER_SPRITE_SHEET
	var reference_height := frame_region.size.y
	if room.player_walking:
		if direction_index == 1:
			player_texture = PLAYER_WALK_LEFT_SHEET
			frame_region = PLAYER_WALK_LEFT_REGIONS[room.player_anim_frame]
			reference_height = 196.0
		else:
			frame_region = PLAYER_WALK_REGIONS[direction_index][room.player_anim_frame]
			reference_height = PLAYER_WALK_REFERENCE_HEIGHTS[direction_index]
	var sprite_scale := pr.size.y * 0.96 * 1.2 / reference_height
	var sprite_size := frame_region.size * sprite_scale
	var sprite_rect := Rect2(
		Vector2(pr.get_center().x - sprite_size.x * 0.5, pr.end.y - sprite_size.y + 1.0),
		sprite_size
	)
	var sprite_tint := Color.WHITE if active else Color(0.78, 0.82, 1.0, 0.5)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	draw_texture_rect_region(player_texture, sprite_rect, frame_region, sprite_tint)

	# 家具仍可通过键盘移动；画面不显示红蓝移动点位。

	# 外框（你所在的世界画粗框）
	draw_rect(Rect2(0, 0, w, h), INK if active else Color(INK, 0.4), false, 3.0 if active else 1.5)


func _player_direction_index(direction: Vector2i) -> int:
	if direction.y < 0:
		return 2
	if direction.x < 0:
		return 1
	if direction.x > 0:
		return 3
	return 0

func _draw_furniture(f: Dictionary, cs: float, is_b: bool) -> void:
	var off: Vector2 = f["offset"]
	var sh: float = f["shake"]
	if sh > 0.0:
		off.x += sin(Time.get_ticks_msec() / 25.0) * 0.12 * sh
	var col: Color = f["color"]
	if is_b:
		col = col.lerp(MIRROR_TINT, 0.22)
	var fixed: bool = not f.get("movable", false)
	if fixed:
		col = col.darkened(0.08)
	if is_b and f["locked"]:
		col = col.darkened(0.2)
	var furniture_texture := _get_room_art_texture(String(f.get("texture", "")))
	if furniture_texture != null:
		_draw_furniture_texture(f, furniture_texture, cs, off, Color.WHITE, true)
	else:
		for c in f["cells"]:
			var cell_bounds := Rect2((Vector2(c) + off) * cs, Vector2(cs, cs))
			_draw_fallback_shadow(cell_bounds)
			draw_rect(cell_bounds, col)
	if f["flash"] > 0.0:
		for c in f["cells"]:
			draw_rect(Rect2((Vector2(c) + off) * cs, Vector2(cs, cs)), Color(1, 1, 1, 0.6 * f["flash"]))
	var at_target: bool = f.get("at_target", false) or f.get("first_trigger_glow", false)
	var selected_fid := String(room.selected.get("id", "")) if not room.selected.is_empty() else ""
	var is_selected := not selected_fid.is_empty() and String(f.get("id", "")) == selected_fid
	var highlight_tint := Color(1, 1, 1, 0)
	if at_target:
		highlight_tint = Color(1.0, 0.82, 0.18, 0.34)
	elif is_selected:
		highlight_tint = Color(1.0, 0.86, 0.3, 0.28)
	elif room.highlight:
		highlight_tint = Color(1, 1, 1, 0.18 if is_b and (fixed or f["locked"]) else 0.28)
	if furniture_texture != null and highlight_tint.a > 0.0:
		_draw_furniture_texture(f, furniture_texture, cs, off, highlight_tint)
	elif furniture_texture == null and at_target:
		for c in f["cells"]:
			draw_rect(Rect2((Vector2(c) + off) * cs, Vector2(cs, cs)), Color(1.0, 0.82, 0.18, 0.16))

	# 图片素材已有物体外观，只有尚未替换的占位家具保留文字。
	if furniture_texture == null:
		var center := Vector2.ZERO
		for c in f["cells"]:
			center += Vector2(c) + Vector2(0.5, 0.5)
		center /= float((f["cells"] as Array).size())
		_text((center + off) * cs, Language.translate(String(f["name"])), 15, INK)
func _draw_furniture_texture(f: Dictionary, texture: Texture2D, cs: float, off: Vector2, modulate: Color = Color.WHITE, cast_shadow: bool = false) -> void:
	var pivot: Vector2i = f.get("pivot", room.NO_PIVOT)
	var rotation := int(f.get("rot", 0))
	if pivot != room.NO_PIVOT and rotation != 0:
		var original_bounds := _cells_rect(f.get("start_cells", f["cells"]))
		var start_pivot: Vector2i = f.get("start_pivot", pivot)
		var relative_rect := Rect2((original_bounds.position - Vector2(start_pivot)) * cs, original_bounds.size * cs)
		var rotation_center := (Vector2(pivot) + off) * cs
		draw_set_transform(rotation_center, float(f.get("rot_dir", 1)) * PI * 0.5 * float(rotation), Vector2.ONE)
		if cast_shadow:
			_draw_texture_fit_shadow(texture, relative_rect)
		_draw_texture_fit(texture, relative_rect, 1.0, modulate)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var bounds := _cells_rect(f["cells"])
	var destination := Rect2((bounds.position + off) * cs, bounds.size * cs)
	if f.get("stretch_texture", false):
		if cast_shadow:
			_draw_texture_rect_shadow(texture, destination)
		draw_texture_rect(texture, destination, false, modulate)
	else:
		if cast_shadow:
			_draw_texture_fit_shadow(texture, destination)
		_draw_texture_fit(texture, destination, 1.0, modulate)
func _draw_texture_fit(texture: Texture2D, bounds: Rect2, scale_factor: float = 1.0, modulate: Color = Color.WHITE) -> void:
	if texture == null or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var fitted_rect := _fitted_texture_rect(texture, bounds, scale_factor)
	draw_texture_rect(texture, fitted_rect, false, modulate)


func _draw_texture_fit_shadow(texture: Texture2D, bounds: Rect2, scale_factor: float = 1.0) -> void:
	if texture == null or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var fitted_rect := _fitted_texture_rect(texture, bounds, scale_factor)
	_draw_soft_shadow(texture, fitted_rect)


func _draw_texture_rect_shadow(texture: Texture2D, bounds: Rect2) -> void:
	if texture == null or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	_draw_soft_shadow(texture, bounds)


func _draw_soft_shadow(texture: Texture2D, object_bounds: Rect2) -> void:
	var shadow_data := _get_soft_shadow_texture(texture)
	if shadow_data.is_empty():
		return
	var shadow_texture: Texture2D = shadow_data["texture"]
	var base_size: Vector2 = shadow_data["base_size"]
	var pad := float(shadow_data["pad"])
	var pad_x := object_bounds.size.x * pad / base_size.x
	var pad_y := object_bounds.size.y * pad / base_size.y
	var shadow_size := object_bounds.size + Vector2(pad_x * 2.0, pad_y * 2.0)
	var light_offset := Vector2(object_bounds.size.x * 0.012, object_bounds.size.y * 0.025)
	var shadow_bounds := Rect2(object_bounds.position - Vector2(pad_x, pad_y) + light_offset, shadow_size)
	var previous_filter := texture_filter
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	draw_texture_rect(shadow_texture, shadow_bounds, false)
	texture_filter = previous_filter


func _get_soft_shadow_texture(texture: Texture2D) -> Dictionary:
	var key := str(texture.get_instance_id())
	if shadow_texture_cache.has(key):
		return shadow_texture_cache[key] as Dictionary
	var source: Image = texture.get_image()
	if source == null or source.is_empty():
		return {}
	var source_size := source.get_size()
	var reduction := minf(1.0, float(SHADOW_MAX_EDGE) / float(maxi(source_size.x, source_size.y)))
	var width := maxi(1, roundi(float(source_size.x) * reduction))
	var height := maxi(1, roundi(float(source_size.y) * reduction))
	if width != source_size.x or height != source_size.y:
		source.resize(width, height, Image.INTERPOLATE_LANCZOS)
	var alpha := PackedFloat32Array()
	alpha.resize(width * height)
	for y in range(height):
		for x in range(width):
			alpha[y * width + x] = source.get_pixel(x, y).a
	var horizontal := PackedFloat32Array()
	horizontal.resize(width * height)
	for y in range(height):
		for x in range(width):
			var value := 0.0
			for k in range(5):
				var sample_x := x + k - 2
				if sample_x >= 0 and sample_x < width:
					value += alpha[y * width + sample_x] * float(SHADOW_KERNEL[k])
			horizontal[y * width + x] = value / 16.0
	var blurred := PackedFloat32Array()
	blurred.resize(width * height)
	for y in range(height):
		for x in range(width):
			var value := 0.0
			for k in range(5):
				var sample_y := y + k - 2
				if sample_y >= 0 and sample_y < height:
					value += horizontal[sample_y * width + x] * float(SHADOW_KERNEL[k])
			blurred[y * width + x] = value / 16.0
	var pad_size := SHADOW_PADDING
	var shadow_image := Image.create(width + pad_size * 2, height + pad_size * 2, false, Image.FORMAT_RGBA8)
	for y in range(height):
		for x in range(width):
			var dapple := 0.94 + 0.06 * sin(float(x) * 0.15 + float(y) * 0.21) * cos(float(y) * 0.12)
			var opacity := clampf(blurred[y * width + x] * 0.29 * dapple, 0.0, 0.22)
			shadow_image.set_pixel(x + pad_size, y + pad_size, Color(0.13, 0.115, 0.105, opacity))
	var result := {
		"texture": ImageTexture.create_from_image(shadow_image),
		"base_size": Vector2(width, height),
		"pad": float(pad_size),
	}
	shadow_texture_cache[key] = result
	return result


func _draw_fallback_shadow(bounds: Rect2) -> void:
	var offset := Vector2(bounds.size.x * 0.025, bounds.size.y * 0.045)
	draw_rect(Rect2(bounds.position + offset, bounds.size), Color(0.12, 0.105, 0.10, 0.10))
	var spread := Vector2(bounds.size.x * 0.045, bounds.size.y * 0.06)
	draw_rect(Rect2(bounds.position + offset - spread, bounds.size + spread * 2.0), Color(0.12, 0.105, 0.10, 0.045))


func _fitted_texture_rect(texture: Texture2D, bounds: Rect2, scale_factor: float = 1.0) -> Rect2:
	var texture_size := Vector2(texture.get_size())
	var fit_scale := minf(bounds.size.x / texture_size.x, bounds.size.y / texture_size.y)
	var fitted_size := texture_size * fit_scale * scale_factor
	return Rect2(bounds.position + (bounds.size - fitted_size) * 0.5, fitted_size)
func _get_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if not texture_cache.has(path):
		texture_cache[path] = load(path) as Texture2D
	return texture_cache[path] as Texture2D


func _get_room_art_texture(path: String) -> Texture2D:
	var source := _get_texture(path)
	if source == null:
		return null
	var room_id := String(room.cfg.get("id", "")) if room != null else ""
	if not ["room1", "room2", "room3"].has(room_id):
		return source
	var cache_key := room_id + "::" + path
	if styled_texture_cache.has(cache_key):
		return styled_texture_cache[cache_key] as Texture2D
	var image := source.get_image()
	if image == null or image.is_empty():
		styled_texture_cache[cache_key] = source
		return source
	var palette := Color("ead9c4")
	match room_id:
		"room1":
			palette = Color("f0ddc2")
		"room2":
			palette = Color("dce6ed")
		"room3":
			palette = Color("f0d9dc")
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var pixel: Color = image.get_pixel(x, y)
			if pixel.a <= 0.0:
				continue
			var darkest := minf(pixel.r, minf(pixel.g, pixel.b))
			var brightest := maxf(pixel.r, maxf(pixel.g, pixel.b))
			if brightest < 0.17 and brightest - darkest < 0.12:
				var ink := Color(0.12, 0.115, 0.13, pixel.a)
				pixel = pixel.lerp(ink, 0.58)
			else:
				var gray := pixel.r * 0.2126 + pixel.g * 0.7152 + pixel.b * 0.0722
				pixel = pixel.lerp(Color(gray, gray, gray, pixel.a), 0.025)
				pixel = pixel.lerp(Color(palette.r, palette.g, palette.b, pixel.a), 0.035)
			image.set_pixel(x, y, pixel)
	var styled_texture := ImageTexture.create_from_image(image)
	styled_texture_cache[cache_key] = styled_texture
	return styled_texture
## 一组格子的外轮廓（只画外边，不画内部格子线）
func _outline(cells: Array, off: Vector2, col: Color, width: float, dashed: bool) -> void:
	var cs: float = room.CS
	var s := {}
	for c in cells:
		s[c] = true
	for c in cells:
		var p := (Vector2(c) + off) * cs
		var sides := [
			[Vector2i(0, -1), p, p + Vector2(cs, 0)],
			[Vector2i(0, 1), p + Vector2(0, cs), p + Vector2(cs, cs)],
			[Vector2i(-1, 0), p, p + Vector2(0, cs)],
			[Vector2i(1, 0), p + Vector2(cs, 0), p + Vector2(cs, cs)],
		]
		for side in sides:
			if s.has(c + side[0]):
				continue
			if dashed:
				_dash(side[1], side[2], col, width)
			else:
				draw_line(side[1], side[2], col, width)


func _dash(a: Vector2, b: Vector2, col: Color, width: float) -> void:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var t := 0.0
	while t < length:
		var e := minf(t + 5.0, length)
		draw_line(a + dir * t, a + dir * e, col, width)
		t += 9.0


func _cells_rect(cells: Array) -> Rect2:
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for c in cells:
		mn.x = minf(mn.x, c.x)
		mn.y = minf(mn.y, c.y)
		mx.x = maxf(mx.x, c.x + 1)
		mx.y = maxf(mx.y, c.y + 1)
	return Rect2(mn, mx - mn)


## 写字。镜像 B 里用反向缩放把字“掰正”，
## 镜像时对文字补偿翻转；世界切换时再抵消整体旋转，始终保持标签正向。
func _text(center: Vector2, text: String, size: int, col: Color, width: float = 160.0) -> void:
	var font: Font = room.font if room.font != null else ThemeDB.fallback_font
	var flip := Vector2(1, -1) if world == "B" else Vector2.ONE
	# 世界整体翻转时保持文字正向，避免当前世界的物体标签倒置。
	draw_set_transform(center, -room.pivot_node.rotation, flip)
	var lines := text.split("\n")
	var line_h := size * 1.2
	var y := -line_h * lines.size() / 2.0 + size * 0.9
	for line in lines:
		draw_string(font, Vector2(-width / 2.0, y), line, HORIZONTAL_ALIGNMENT_CENTER, width, size, col)
		y += line_h
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


