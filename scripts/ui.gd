extends Node
## ============================================================
##  界面：对话框、提示、MP3 屏幕、记忆碎片、黑屏、闭眼、回忆泛黄、结局
##  全部用代码搭，不需要在编辑器里拖节点。
## ============================================================

signal advanced
signal text_finished
signal auto_gap_wait_completed
signal player_name_submitted(value: String)
signal return_to_name_requested
signal exit_requested

const W := 1280.0
const H := 720.0

var dialogue_open := false
var typing_speed := 45.0          # 每秒显示多少个字

var root: Control
var side_panel_root: Control
var content_offset := Vector2.ZERO
var backdrop_material: ShaderMaterial
var backdrop_rect: ColorRect
var fx_material: ShaderMaterial
var fx_rect: ColorRect
var fade_rect: ColorRect
var startup_black_rect: ColorRect
var eye_overlay: ColorRect
var eye_material: ShaderMaterial
var dlg_panel: Control
var dlg_frame: TextureRect
var dlg_scroll: ScrollContainer
var dlg_scrollbar: VScrollBar
var dlg_scroll_thumb: Panel
var dlg_text: RichTextLabel
var dlg_arrow: TextureRect
var continue_prompt: RichTextLabel
var bubble_panel: Control
var bubble_frame: TextureRect
var bubble_avatar: TextureRect
var bubble_content: Control
var bubble_text: Label
var bubble_tail: Polygon2D
var title_label: Label
var room_title: Label
var world_label: Label
var map_label_top: Label
var map_label_bottom: Label
var frag_icons: Array = []
var _shown := 0.0
var _line_typing_active := false
var _paragraph_break_pending := false
var _waiting_for_continue := false
var _auto_gap_waiting := false
var _auto_gap_wait_version := 0
var _continue_prompt_alpha := 0.0
var _continue_prompt_last_shown_ms := -10000
var _continue_prompt_version := 0
var _continue_prompt_tween: Tween
var _bubble_shown := 0.0
var _bubble_only_dialogue := false
var _active_dialogue_room_id := ""
var _last_dialogue_room_id := ""
var _last_dialogue_speaker := ""
var _line_text_start := 0
var _line_text_length := 0
var _follow_dialogue_tail := true
var _programmatic_dialogue_scroll := false
var _memory_text_active := false
var _recollection_color_active := false
var name_entry: LineEdit
var name_prompt: Control
var language_button: TextureButton
var _language_button_hovered := false
var _language_button_tween: Tween
var game_exit_button: TextureButton
var _game_exit_button_hovered := false
var _game_exit_button_tween: Tween
var dialogue_bg_color := Color(0.065, 0.065, 0.085, 0.92)
var dialogue_border_color := Color("55556a")

const SPEAKER_COLORS := {
	"旁白": Color("c9c9d6"),
	"自语": Color("ffd687"),
	"道具": Color("ffd687"),
	"回忆": Color("e8c9a0"),
	"UI": Color("c9c9d6"),
	"提示": Color("c9c9d6"),
	"妈妈（微信）": Color("c4d6ff"),
	"MP3": Color("c9c9d6"),
	"大头": Color("8fd18f"),
	"红美": Color("ff9fb5"),
	"他": Color("9fc3ff"),
	"十七岁的你": Color("9fc3ff"),
	"十七岁的他": Color("e8c9a0"),
}

const FRAGMENT_ORDER := ["发霉的校服", "扑克牌", "照片"]
const FRAGMENT_TEXTURES := [
	"res://assets/rooms/room1/uniform_fill.png",
	"res://assets/rooms/room2/cards_simplified.png",
	"res://assets/rooms/room3/photo_worn.png",
]

const BACKDROP_SHADER := """
shader_type canvas_item;
uniform vec3 center_tone = vec3(0.08, 0.08, 0.10);
uniform vec3 edge_tone = vec3(0.025, 0.027, 0.035);
uniform vec3 glow_tone = vec3(0.48, 0.40, 0.30);
float hash_noise(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	vec2 uv = UV;
	float radial = length((uv - vec2(0.62, 0.5)) * vec2(1.0, 0.82));
	float center_blend = 1.0 - smoothstep(0.10, 0.62, radial);
	vec3 color = mix(edge_tone, center_tone, center_blend * 0.62);
	float vignette = smoothstep(0.34, 0.82, radial);
	color = mix(color, edge_tone, vignette * 0.56);
	float dx = max(max(0.335 - uv.x, uv.x - 0.900), 0.0);
	float dy = max(max(0.025 - uv.y, uv.y - 0.975), 0.0);
	float edge_distance = length(vec2(dx, dy));
	float halo = exp(-edge_distance * edge_distance / 0.0048);
	float wide_halo = exp(-edge_distance * edge_distance / 0.024);
	float low_glow = exp(-radial * radial * 2.6);
	color += glow_tone * (halo * 0.075 + wide_halo * 0.020 + low_glow * 0.016);
	float fine_grain = (hash_noise(floor(uv * vec2(960.0, 540.0))) - 0.5) * 0.038;
	float coarse_grain = (hash_noise(floor(uv * vec2(180.0, 102.0))) - 0.5) * 0.026;
	color += vec3(fine_grain + coarse_grain);
	color *= 0.93;
	COLOR = vec4(color, 1.0);
}
"""

const FX_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float sepia : hint_range(0.0, 1.0) = 0.0;
uniform float blur : hint_range(0.0, 6.0) = 0.0;
uniform float ambient : hint_range(0.0, 1.0) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.12) = 0.04;
uniform vec3 ambient_tint = vec3(1.0, 0.95, 0.84);
float pool(vec2 p, vec2 center, vec2 radius) {
	vec2 q = (p - center) / radius;
	return exp(-dot(q, q) * 1.35);
}
float hash_noise(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, blur).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 sep = vec3(g * 1.08, g * 0.93, g * 0.72);
	c = mix(c, sep, sepia);
	vec2 d = UV - vec2(0.5);
	float sepia_vig = 1.0 - dot(d, d) * 1.8 * sepia;
	vec2 p = UV;
	float inside_x = smoothstep(0.335, 0.370, p.x) * (1.0 - smoothstep(0.865, 0.900, p.x));
	float inside_y = smoothstep(0.005, 0.045, p.y) * (1.0 - smoothstep(0.955, 0.995, p.y));
	float room_mask = inside_x * inside_y;
	float edge_x = abs(p.x - 0.617) / 0.266;
	float edge_y = abs(p.y - 0.5) / 0.49;
	float edge_vignette = smoothstep(0.62, 1.0, max(edge_x, edge_y));
	float window_pool = 0.0;
	window_pool += pool(p, vec2(0.41, 0.15), vec2(0.085, 0.14));
	window_pool += pool(p, vec2(0.617, 0.15), vec2(0.085, 0.14));
	window_pool += pool(p, vec2(0.82, 0.15), vec2(0.085, 0.14));
	window_pool += pool(p, vec2(0.41, 0.85), vec2(0.085, 0.14));
	window_pool += pool(p, vec2(0.617, 0.85), vec2(0.085, 0.14));
	window_pool += pool(p, vec2(0.82, 0.85), vec2(0.085, 0.14));
	float beam_left = exp(-pow((p.x - (0.41 + (p.y - 0.15) * 0.14)) / 0.10, 2.0) - pow((p.y - 0.15) / 0.52, 2.0));
	float beam_right = exp(-pow((p.x - (0.82 - (p.y - 0.15) * 0.12)) / 0.11, 2.0) - pow((p.y - 0.15) / 0.48, 2.0));
	float broad_mottle = sin(p.x * 23.0 + sin(p.y * 12.0)) * cos(p.y * 19.0 - sin(p.x * 16.0));
	float fine_mottle = sin(p.x * 47.0 + sin(p.y * 29.0)) * cos(p.y * 41.0 - sin(p.x * 33.0));
	float mottle = broad_mottle * 0.5 + fine_mottle * 0.22;
	float dapple = max(mottle, 0.0);
	float shadow_mottle = max(-mottle, 0.0);
	float light_amount = 0.016 + window_pool * 0.032 + (beam_left + beam_right) * 0.032 + dapple * 0.036;
	vec3 tint = mix(vec3(1.0), ambient_tint, 0.14);
	vec3 lit = mix(c, c * tint, ambient * room_mask * 0.08);
	lit += tint * ambient * room_mask * light_amount;
	lit *= 1.0 - ambient * room_mask * edge_vignette * 0.34;
	lit *= 1.0 - ambient * room_mask * shadow_mottle * 0.10;
	float fine_grain = (hash_noise(floor(SCREEN_UV * vec2(960.0, 540.0))) - 0.5) * grain_strength;
	float coarse_grain = (hash_noise(floor(SCREEN_UV * vec2(190.0, 107.0))) - 0.5) * grain_strength * 0.55;
	lit += vec3(fine_grain + coarse_grain) * ambient * room_mask;
	COLOR = vec4(lit * sepia_vig * 0.92, 1.0);
}
"""

const EYE_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float close_amount : hint_range(0.0, 1.0) = 0.0;
uniform float blur_level : hint_range(0.0, 4.0) = 0.0;
uniform float feather : hint_range(0.008, 0.08) = 0.032;
void fragment() {
    float closure = clamp(close_amount, 0.0, 1.0);
    float upper_edge = closure * 0.5;
    float lower_edge = 1.0 - closure * 0.5;
    float upper_lid = (1.0 - smoothstep(upper_edge - feather, upper_edge + feather, UV.y)) * closure;
    float lower_lid = smoothstep(lower_edge - feather, lower_edge + feather, UV.y) * closure;
    float lid_mask = max(upper_lid, lower_lid);
    float fully_closed = smoothstep(0.985, 1.0, closure);
    vec3 scene = textureLod(screen_tex, SCREEN_UV, clamp(blur_level, 0.0, 4.0)).rgb;
    vec3 lid_color = vec3(0.003, 0.004, 0.008);
    float upper_rim = exp(-pow((UV.y - upper_edge) / feather, 2.0)) * closure;
    float lower_rim = exp(-pow((UV.y - lower_edge) / feather, 2.0)) * closure;
    float rim = max(upper_rim, lower_rim) * (1.0 - fully_closed);
    vec3 color = mix(scene, lid_color, lid_mask);
    color += vec3(0.020, 0.018, 0.022) * rim * (1.0 - lid_mask);
    color = mix(color, vec3(0.0), fully_closed);
    COLOR = vec4(color, 1.0);
}
"""


func build(font: Font) -> void:
	# 背景渐变位于房间画面下方，房间边缘带同色柔光。
	var backdrop_layer := CanvasLayer.new()
	backdrop_layer.layer = -10
	add_child(backdrop_layer)
	backdrop_rect = ColorRect.new()
	backdrop_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop_shader := Shader.new()
	backdrop_shader.code = BACKDROP_SHADER
	backdrop_material = ShaderMaterial.new()
	backdrop_material.shader = backdrop_shader
	backdrop_rect.material = backdrop_material
	backdrop_layer.add_child(backdrop_rect)

	# 第 5 层：后期效果（泛黄 / 模糊），在地图上面、文字下面
	var fx_layer := CanvasLayer.new()
	fx_layer.layer = 5
	add_child(fx_layer)
	fx_rect = ColorRect.new()
	fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = FX_SHADER
	fx_material = ShaderMaterial.new()
	fx_material.shader = sh
	fx_material.set_shader_parameter("sepia", 0.0)
	fx_material.set_shader_parameter("blur", 0.0)
	fx_material.set_shader_parameter("ambient", 0.0)
	fx_rect.material = fx_material
	fx_rect.visible = false
	fx_layer.add_child(fx_rect)

	# 第 10 层：所有界面
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	root = Control.new()
	root.position = Vector2.ZERO
	root.size = Vector2(W, H)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	if font != null:
		th.default_font = font
	th.default_font_size = 18
	root.theme = th
	layer.add_child(root)
	var startup_background_layer := CanvasLayer.new()
	startup_background_layer.layer = 9
	add_child(startup_background_layer)
	startup_black_rect = ColorRect.new()
	startup_black_rect.color = Color.BLACK
	startup_black_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	startup_black_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	startup_background_layer.add_child(startup_black_rect)
	startup_black_rect.visible = false

	_build_side_panels()

	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 15
	add_child(fade_layer)
	fade_rect = ColorRect.new()
	fade_rect.color = Color.BLACK
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_layer.add_child(fade_rect)
	fade_rect.modulate.a = 0.0
	var eye_layer := CanvasLayer.new()
	eye_layer.layer = 20
	add_child(eye_layer)
	eye_overlay = ColorRect.new()
	eye_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	eye_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var eye_shader := Shader.new()
	eye_shader.code = EYE_SHADER
	eye_material = ShaderMaterial.new()
	eye_material.shader = eye_shader
	eye_overlay.material = eye_material
	eye_overlay.visible = false
	eye_layer.add_child(eye_overlay)

	title_label = _label(Vector2(0, 300), Vector2(W, 80), 40, Color.WHITE)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.modulate.a = 0.0

	_build_dialogue()
	_build_game_exit_button()
	_build_self_talk_bubble()
	_build_name_prompt()
	set_room_backdrop("room1")


func set_content_scale(scale_factor: float) -> void:
	var view_size := get_viewport().get_visible_rect().size
	content_offset = (view_size - Vector2(W, H)) * 0.5
	root.scale = Vector2.ONE * scale_factor
	root.position = content_offset + Vector2(W, H) * (1.0 - scale_factor) * 0.5


func play_startup_splash() -> void:
	RenderingServer.set_default_clear_color(Color.BLACK)
	startup_black_rect.visible = true
	await _play_splash_logo(1.0, 3.0, 0.75)

func play_ending_splash() -> void:
	RenderingServer.set_default_clear_color(Color.BLACK)
	var splash_layer := CanvasLayer.new()
	splash_layer.layer = 30
	add_child(splash_layer)

	var splash := Control.new()
	splash_layer.add_child(splash)
	splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	splash.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var scene_fade := ColorRect.new()
	scene_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	scene_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splash.add_child(scene_fade)
	scene_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var logo := TextureRect.new()
	logo.texture = load("res://assets/ui/splash_logo.png") as Texture2D
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.modulate.a = 0.0
	splash.add_child(logo)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var target_size := Vector2(minf(viewport_size.x * 0.66, 820.0), minf(viewport_size.y * 0.70, 500.0))
	var texture_size := logo.texture.get_size()
	var logo_scale := minf(target_size.x / texture_size.x, target_size.y / texture_size.y)
	logo.size = texture_size * logo_scale
	logo.position = (viewport_size - logo.size) * 0.5

	var final_fade := ColorRect.new()
	final_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	final_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splash.add_child(final_fade)
	final_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var scene_fade_tween := create_tween()
	scene_fade_tween.tween_property(scene_fade, "color:a", 1.0, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await scene_fade_tween.finished

	var logo_fade_tween := create_tween()
	logo_fade_tween.tween_property(logo, "modulate:a", 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await logo_fade_tween.finished
	await get_tree().create_timer(3.0).timeout

	var screen_fade_tween := create_tween()
	screen_fade_tween.tween_property(final_fade, "color:a", 1.0, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await screen_fade_tween.finished
	splash_layer.queue_free()

func _play_splash_logo(fade_in_duration: float, hold_duration: float, fade_out_duration: float) -> void:
	var splash_layer := CanvasLayer.new()
	splash_layer.layer = 30
	add_child(splash_layer)
	var splash := Control.new()
	splash.position = Vector2.ZERO
	splash.size = Vector2(W, H)
	splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splash_layer.add_child(splash)
	var black := ColorRect.new()
	black.size = Vector2(W, H)
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splash.add_child(black)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/ui/splash_logo.png") as Texture2D
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	logo.position = Vector2(230, 110)
	logo.size = Vector2(820, 500)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.modulate.a = 0.0
	splash.add_child(logo)
	var fade_in := create_tween()
	fade_in.tween_property(logo, "modulate:a", 1.0, fade_in_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await fade_in.finished
	if hold_duration > 0.0:
		await get_tree().create_timer(hold_duration).timeout
	var fade_out := create_tween()
	fade_out.tween_property(logo, "modulate:a", 0.0, fade_out_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await fade_out.finished
	splash_layer.queue_free()

func _add_menu_texture(parent: Control, asset_path: String, draw_position: Vector2, draw_size: Vector2) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load(asset_path) as Texture2D
	sprite.centered = false
	sprite.position = draw_position
	sprite.scale = draw_size / sprite.texture.get_size()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(sprite)
	return sprite
func _build_name_prompt() -> void:
	name_prompt = Control.new()
	name_prompt.size = Vector2(W, H)
	name_prompt.mouse_filter = Control.MOUSE_FILTER_STOP
	name_prompt.visible = false
	root.add_child(name_prompt)
	# Place the supplied PNGs as separate layers on the same 16:9 design grid.
	_add_menu_texture(name_prompt, "res://assets/ui/start_controller_frame.png", Vector2(240.0, 191.3), Vector2(788.7, 324.7))
	_add_menu_texture(name_prompt, "res://assets/ui/start_icon.png", Vector2(510.7, 273.3), Vector2(82.0, 78.7))
	_add_menu_texture(name_prompt, "res://assets/ui/start_title.png", Vector2(592.0, 274.0), Vector2(232.7, 74.7))
	_add_menu_texture(name_prompt, "res://assets/ui/start_input.png", Vector2(508.0, 378.0), Vector2(252.7, 34.0))
	_add_menu_texture(name_prompt, "res://assets/ui/start_ok.png", Vector2(546.0, 428.0), Vector2(24.7, 17.3))
	_add_menu_texture(name_prompt, "res://assets/ui/start_exit.png", Vector2(688.7, 428.0), Vector2(38.0, 16.7))
	# The hands PNG reaches the bottom edge of the 16:9 game frame exactly.
	_add_menu_texture(name_prompt, "res://assets/ui/start_hands.png", Vector2(226.7, 422.0), Vector2(826.7, 354.7))
	var english_icon := load("res://assets/ui/language_english.png") as Texture2D
	language_button = TextureButton.new()
	language_button.texture_normal = english_icon
	language_button.texture_hover = english_icon
	language_button.texture_pressed = english_icon
	language_button.texture_disabled = english_icon
	language_button.ignore_texture_size = true
	language_button.stretch_mode = TextureButton.STRETCH_SCALE
	language_button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	language_button.size = english_icon.get_size() * 0.7
	language_button.position = Vector2(W - 38.0 - language_button.size.x, H - 38.0 - language_button.size.y + 30.0)
	language_button.pivot_offset = language_button.size * 0.5
	language_button.focus_mode = Control.FOCUS_NONE
	language_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		language_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	language_button.pressed.connect(_toggle_language)
	language_button.button_down.connect(_on_language_button_down)
	language_button.button_up.connect(_on_language_button_up)
	language_button.mouse_entered.connect(_on_language_button_mouse_entered)
	language_button.mouse_exited.connect(_on_language_button_mouse_exited)
	name_prompt.add_child(language_button)
	name_entry = LineEdit.new()
	name_entry.position = Vector2(582, 378)
	name_entry.size = Vector2(168, 34)
	name_entry.placeholder_text = ""
	name_entry.max_length = 24
	name_entry.alignment = HORIZONTAL_ALIGNMENT_LEFT

	name_entry.add_theme_font_size_override("font_size", 18)
	name_entry.add_theme_color_override("font_color", Color("f4e6c7"))
	name_entry.add_theme_color_override("font_selected_color", Color("f4e6c7"))
	name_entry.add_theme_color_override("caret_color", Color("f4e6c7"))
	name_entry.add_theme_color_override("font_placeholder_color", Color("b9ae94"))
	name_entry.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	name_entry.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	name_entry.add_theme_stylebox_override("read_only", StyleBoxEmpty.new())
	name_entry.mouse_filter = Control.MOUSE_FILTER_STOP
	name_prompt.add_child(name_entry)
	var ok_button := Button.new()
	ok_button.position = Vector2(520, 419)
	ok_button.size = Vector2(100, 42)
	ok_button.flat = true
	ok_button.focus_mode = Control.FOCUS_NONE
	ok_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		ok_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	ok_button.pressed.connect(_submit_player_name)
	name_prompt.add_child(ok_button)
	var exit_button := Button.new()
	exit_button.position = Vector2(670, 419)
	exit_button.size = Vector2(100, 42)
	exit_button.flat = true
	exit_button.focus_mode = Control.FOCUS_NONE
	exit_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		exit_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	exit_button.pressed.connect(func() -> void: exit_requested.emit())
	name_prompt.add_child(exit_button)
	name_entry.text_submitted.connect(func(_value: String) -> void: _submit_player_name())


func _toggle_language() -> void:
	Language.toggle_language()


func _animate_language_button(scale_factor: float, tint: Color) -> void:
	if _language_button_tween != null and _language_button_tween.is_running():
		_language_button_tween.kill()
	_language_button_tween = create_tween()
	_language_button_tween.set_parallel(true)
	_language_button_tween.tween_property(language_button, "scale", Vector2.ONE * scale_factor, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_language_button_tween.tween_property(language_button, "modulate", tint, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _on_language_button_down() -> void:
	_animate_language_button(0.9, Color(0.76, 0.76, 0.76, 1.0))


func _on_language_button_up() -> void:
	_animate_language_button(1.05 if _language_button_hovered else 1.0, Color.WHITE)


func _on_language_button_mouse_entered() -> void:
	_language_button_hovered = true
	_animate_language_button(1.05, Color.WHITE)


func _on_language_button_mouse_exited() -> void:
	_language_button_hovered = false
	_animate_language_button(1.0, Color.WHITE)


func _build_game_exit_button() -> void:
	var return_icon := load("res://assets/ui/RETERN.png") as Texture2D
	game_exit_button = TextureButton.new()
	game_exit_button.texture_normal = return_icon
	game_exit_button.texture_hover = return_icon
	game_exit_button.texture_pressed = return_icon
	game_exit_button.texture_disabled = return_icon
	game_exit_button.ignore_texture_size = true
	game_exit_button.stretch_mode = TextureButton.STRETCH_SCALE
	game_exit_button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	game_exit_button.focus_mode = Control.FOCUS_NONE
	game_exit_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	game_exit_button.modulate = Color(1.0, 1.0, 1.0, 0.7)
	game_exit_button.size = return_icon.get_size() * 0.6
	game_exit_button.position = Vector2(1096.0 - game_exit_button.size.x, dlg_panel.position.y + dlg_panel.size.y - game_exit_button.size.y)
	# Pin the visual right and bottom edges to the room and dialogue boundaries,
	# including while the hover/press scale animation runs.
	game_exit_button.pivot_offset = game_exit_button.size
	game_exit_button.pressed.connect(func() -> void: return_to_name_requested.emit())
	game_exit_button.button_down.connect(_on_game_exit_button_down)
	game_exit_button.button_up.connect(_on_game_exit_button_up)
	game_exit_button.mouse_entered.connect(_on_game_exit_button_mouse_entered)
	game_exit_button.mouse_exited.connect(_on_game_exit_button_mouse_exited)
	side_panel_root.add_child(game_exit_button)
	game_exit_button.disabled = true


func _animate_game_exit_button(scale_factor: float, tint: Color) -> void:
	if _game_exit_button_tween != null and _game_exit_button_tween.is_running():
		_game_exit_button_tween.kill()
	_game_exit_button_tween = create_tween()
	_game_exit_button_tween.set_parallel(true)
	_game_exit_button_tween.tween_property(game_exit_button, "scale", Vector2.ONE * scale_factor, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_game_exit_button_tween.tween_property(game_exit_button, "modulate", tint, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _on_game_exit_button_down() -> void:
	_animate_game_exit_button(0.9, Color(0.76, 0.76, 0.76, 0.7))


func _on_game_exit_button_up() -> void:
	_animate_game_exit_button(1.05 if _game_exit_button_hovered else 1.0, Color(1.0, 1.0, 1.0, 0.7))


func _on_game_exit_button_mouse_entered() -> void:
	_game_exit_button_hovered = true
	_animate_game_exit_button(1.05, Color(1.0, 1.0, 1.0, 0.7))


func _on_game_exit_button_mouse_exited() -> void:
	_game_exit_button_hovered = false
	_animate_game_exit_button(1.0, Color(1.0, 1.0, 1.0, 0.7))


func ask_player_name() -> String:
	name_entry.clear()
	startup_black_rect.visible = true
	name_prompt.modulate.a = 0.0
	name_prompt.visible = true
	var menu_fade := create_tween()
	menu_fade.tween_property(name_prompt, "modulate:a", 1.0, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await menu_fade.finished
	name_entry.grab_focus()
	var value: String = await player_name_submitted
	name_prompt.visible = false
	startup_black_rect.visible = false
	name_prompt.modulate.a = 1.0
	return value

func _submit_player_name() -> void:
	var value := name_entry.text.strip_edges()
	if value.is_empty():
		value = Language.translate("他")
	player_name_submitted.emit(value)


func _rect(pos: Vector2, size: Vector2, col: Color) -> ColorRect:
	var r := ColorRect.new()
	r.position = pos
	r.size = size
	r.color = col
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(r)
	return r


func _label(pos: Vector2, size: Vector2, font_size: int, col: Color, parent: Node = null) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = size
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(parent if parent != null else root).add_child(l)
	return l


func _panel_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _build_side_panels() -> void:
	# 左侧只保留房间和当前世界信息；操作区域置于屏幕中央。
	side_panel_root = Control.new()
	side_panel_root.size = Vector2(W, H)
	side_panel_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(side_panel_root)
	map_label_top = _label(Vector2(194, 170), Vector2(96, 30), 16, Color.WHITE, side_panel_root)
	map_label_top.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	map_label_top.visible = false
	map_label_bottom = _label(Vector2(194, 518), Vector2(96, 30), 16, Color("8a8a99"), side_panel_root)
	map_label_bottom.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	map_label_bottom.visible = false

	room_title = _label(Vector2(24, 24), Vector2(270, 34), 18, Color.WHITE, side_panel_root)
	room_title.visible = false
	world_label = _label(Vector2(24, 62), Vector2(270, 28), 15, Color("ffcf6b"), side_panel_root)
	world_label.visible = false

	# 右侧仅显示三件记忆物的图像收集进度，不再显示歌曲信息或标题。
	for i in range(FRAGMENT_ORDER.size()):
		var icon := TextureRect.new()
		icon.position = Vector2(1170, 58 + i * 90)
		icon.size = Vector2(72, 72)
		icon.texture = load(FRAGMENT_TEXTURES[i]) as Texture2D
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.modulate = Color(0.42, 0.42, 0.48, 0.72)
		side_panel_root.add_child(icon)
		frag_icons.append(icon)


func _build_dialogue() -> void:
	dlg_panel = Control.new()
	dlg_panel.position = Vector2(69, 16)
	dlg_panel.size = Vector2(312, 688)
	dlg_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dlg_panel)

	dlg_frame = TextureRect.new()
	dlg_frame.position = Vector2.ZERO
	dlg_frame.size = dlg_panel.size
	dlg_frame.texture = load("res://assets/ui/dialogue_sidebar.png") as Texture2D
	dlg_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dlg_frame.stretch_mode = TextureRect.STRETCH_SCALE
	dlg_frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	dlg_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dlg_panel.add_child(dlg_frame)

	dlg_scroll = ScrollContainer.new()
	# Keep the scrollbar anchored on the right while centering the text between
	# the sidebar edge and the scrollbar.
	dlg_scroll.position = Vector2(0, 54)
	dlg_scroll.size = Vector2(302, 570)
	dlg_scroll.get_v_scroll_bar().custom_minimum_size = Vector2(12, 0)
	dlg_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	dlg_scroll.focus_mode = Control.FOCUS_NONE
	dlg_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	dlg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	dlg_panel.add_child(dlg_scroll)

	var dlg_text_frame := MarginContainer.new()
	dlg_text_frame.custom_minimum_size = Vector2(290, 0)
	dlg_text_frame.add_theme_constant_override("margin_left", 29)
	dlg_text_frame.add_theme_constant_override("margin_right", 29)
	dlg_text_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dlg_scroll.add_child(dlg_text_frame)

	dlg_text = RichTextLabel.new()
	dlg_text.custom_minimum_size = Vector2(232, 0)
	dlg_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dlg_text.focus_mode = Control.FOCUS_NONE
	dlg_text.fit_content = true
	dlg_text.scroll_active = false
	dlg_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dlg_text.add_theme_font_size_override("normal_font_size", 16)
	dlg_text.add_theme_constant_override("line_separation", 5)
	dlg_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dlg_text_frame.add_child(dlg_text)
	dlg_scrollbar = dlg_scroll.get_v_scroll_bar()
	dlg_scrollbar.mouse_filter = Control.MOUSE_FILTER_STOP
	dlg_scrollbar.focus_mode = Control.FOCUS_NONE
	var empty_grabber := StyleBoxEmpty.new()
	dlg_scrollbar.add_theme_stylebox_override("grabber", empty_grabber)
	dlg_scrollbar.add_theme_stylebox_override("grabber_highlight", empty_grabber)
	dlg_scrollbar.add_theme_stylebox_override("grabber_pressed", empty_grabber)
	dlg_scroll_thumb = Panel.new()
	dlg_scroll_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var thumb_style := StyleBoxFlat.new()
	thumb_style.bg_color = Color("aaa7a0")
	thumb_style.border_color = Color("403c39")
	thumb_style.set_border_width_all(1)
	thumb_style.set_corner_radius_all(0)
	thumb_style.anti_aliasing = false
	dlg_scroll_thumb.add_theme_stylebox_override("panel", thumb_style)
	dlg_scrollbar.add_child(dlg_scroll_thumb)
	dlg_scrollbar.value_changed.connect(_on_dialogue_scroll_changed)

	dlg_arrow = TextureRect.new()
	dlg_arrow.position = Vector2(272, 642)
	dlg_arrow.size = Vector2(24, 20)
	dlg_arrow.texture = load("res://assets/ui/dialogue_scroll_arrow.png") as Texture2D
	dlg_arrow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dlg_arrow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	dlg_arrow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	dlg_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dlg_panel.add_child(dlg_arrow)
	continue_prompt = RichTextLabel.new()
	continue_prompt.position = Vector2(29, 642)
	continue_prompt.size = Vector2(232, 20)
	continue_prompt.text = "Click To Continue"
	continue_prompt.fit_content = false
	continue_prompt.scroll_active = false
	continue_prompt.add_theme_font_size_override("normal_font_size", 16)
	continue_prompt.add_theme_color_override("default_color", Color("e9e4d8"))
	continue_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	continue_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	continue_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dlg_panel.add_child(continue_prompt)
	continue_prompt.visible = false
	dlg_panel.visible = false

func _build_self_talk_bubble() -> void:
	bubble_panel = Control.new()
	bubble_panel.size = Vector2(478, 130)
	bubble_panel.scale = Vector2.ONE / 1.5
	bubble_panel.custom_minimum_size = bubble_panel.size
	bubble_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bubble_panel)
	bubble_frame = TextureRect.new()
	bubble_frame.position = Vector2.ZERO
	bubble_frame.size = bubble_panel.size
	bubble_frame.texture = load("res://assets/ui/dialogue_frame.png") as Texture2D
	bubble_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bubble_frame.stretch_mode = TextureRect.STRETCH_SCALE
	bubble_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble_frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bubble_panel.add_child(bubble_frame)
	bubble_avatar = TextureRect.new()
	bubble_avatar.position = Vector2(24, 20)
	bubble_avatar.size = Vector2(76, 89)
	bubble_avatar.texture = load("res://assets/ui/player_portrait.png") as Texture2D
	bubble_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bubble_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bubble_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble_avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bubble_panel.add_child(bubble_avatar)
	bubble_content = Control.new()
	bubble_content.position = Vector2(112, 16)
	bubble_content.custom_minimum_size = Vector2(340, 98)
	bubble_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble_panel.add_child(bubble_content)
	bubble_text = _label(Vector2(0, 16), Vector2(340, 82), 18, Color("252329"), bubble_content)
	bubble_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble_tail = Polygon2D.new()
	bubble_tail.polygon = PackedVector2Array([Vector2.ZERO, Vector2(18, 0), Vector2(9, 12)])
	bubble_tail.color = Color("f3eee2")
	bubble_tail.scale = Vector2.ONE / 1.5
	root.add_child(bubble_tail)
	bubble_panel.visible = false
	bubble_tail.visible = false


# ------------------------------------------------------------
#  对话
# ------------------------------------------------------------
func show_line(speaker: String, text: String) -> void:
	dialogue_open = true
	_bubble_only_dialogue = false
	bubble_panel.visible = false
	bubble_tail.visible = false
	_append_dialogue_line(speaker, Language.translate(text))
	var memory := _memory_text_active or speaker == "回忆" or speaker == "十七岁的他"
	dlg_frame.modulate = Color("fff1d8") if memory else Color.WHITE


func hide_dialogue() -> void:
	dialogue_open = false
	_bubble_only_dialogue = false
	dlg_panel.visible = dlg_text.get_total_character_count() > 0
	dlg_panel.modulate.a = 1.0
	hide_self_talk_bubble()


func hide_self_talk_bubble() -> void:
	bubble_panel.visible = false
	bubble_tail.visible = false
	_bubble_only_dialogue = false


func is_text_typing() -> bool:
	if _line_typing_active:
		return true
	if _bubble_only_dialogue and bubble_panel != null and bubble_panel.visible:
		return bubble_text.visible_characters >= 0 and bubble_text.visible_characters < bubble_text.get_total_character_count()
	return false


func self_talk_bubble_active() -> bool:
	return _bubble_only_dialogue and bubble_panel != null and bubble_panel.visible


func dismiss_self_talk_bubble() -> void:
	if not _bubble_only_dialogue:
		return
	hide_self_talk_bubble()
	advanced.emit()


func show_self_talk(text: String, room: Node2D) -> void:
	dialogue_open = true
	_bubble_only_dialogue = true
	_bubble_shown = 0.0
	dlg_frame.modulate = Color.WHITE
	bubble_text.text = Language.translate(text)
	bubble_text.visible_characters = 0
	bubble_content.custom_minimum_size = Vector2(340, 98)
	bubble_text.size = Vector2(340, 76)
	bubble_panel.custom_minimum_size = Vector2(478, 130)
	bubble_panel.size = bubble_panel.custom_minimum_size
	var active_view: Node2D = room.view_a if room.world == "A" else room.view_b
	var head := active_view.to_global((room.player_draw + Vector2(1.0, 0.0)) * room.CS)
	head = root.get_global_transform().affine_inverse() * head
	var visible_size := bubble_panel.size * bubble_panel.scale
	bubble_panel.position = Vector2(
		clampf(head.x - visible_size.x / 2.0, 16.0, W - visible_size.x - 16.0),
		clampf(head.y - visible_size.y - 14.0, 16.0, H - visible_size.y - 30.0)
	)
	var tail_x := clampf(head.x - bubble_panel.position.x, 18.0, visible_size.x - 18.0) - 9.0
	bubble_tail.position = bubble_panel.position + Vector2(tail_x, visible_size.y - 1.0)
	bubble_panel.visible = true
	bubble_tail.visible = true


func _append_dialogue_line(speaker: String, text: String) -> void:
	var should_follow := true
	var recollection_style := _memory_text_active or _recollection_color_active or speaker in ["回忆", "十七岁的他", "道具"]
	if not _last_dialogue_room_id.is_empty() and _last_dialogue_room_id != _active_dialogue_room_id:
		dlg_text.add_text("\n\n")
		_last_dialogue_speaker = ""
	elif not _last_dialogue_speaker.is_empty() and _last_dialogue_speaker != speaker:
		dlg_text.add_text("\n")
	var old_total := dlg_text.get_total_character_count()
	var display_speaker := _display_speaker(speaker)
	var speaker_prefix := "" if display_speaker.is_empty() else display_speaker + (": " if Language.is_english() else "： ")
	var speaker_color: Color = Color("e8c9a0") if recollection_style else SPEAKER_COLORS.get(speaker, Color("9fc3ff"))
	var text_color := Color("f3dcb8") if recollection_style else _dialogue_text_color(speaker)
	if not speaker_prefix.is_empty():
		dlg_text.push_color(speaker_color)
		dlg_text.add_text(speaker_prefix)
		dlg_text.pop()
	dlg_text.push_color(text_color)
	dlg_text.add_text(text)
	dlg_text.pop()
	dlg_text.add_text("\n")
	_line_text_start = old_total + speaker_prefix.length()
	_line_text_length = text.length()
	dlg_text.visible_characters = old_total
	_shown = float(old_total)
	_line_typing_active = true
	_follow_dialogue_tail = should_follow
	dlg_panel.visible = true
	dlg_panel.modulate.a = 1.0
	_last_dialogue_room_id = _active_dialogue_room_id
	_last_dialogue_speaker = speaker


func _display_speaker(speaker: String) -> String:
	if speaker in ["旁白", "十七岁的他", "UI", "提示", "道具"]:
		return ""
	if speaker == "妈妈（微信）":
		return Language.translate("妈妈")
	return Language.translate(speaker)


func _dialogue_text_color(speaker: String) -> Color:
	if speaker == "道具":
		return Color("f3dcb8")
	if speaker == "回忆":
		return Color("f3dcb8")
	if speaker == "自语":
		return Color("ffd687")
	return Color("e9e4d8")


func _update_dialogue_scroll_thumb() -> void:
	if dlg_scrollbar == null or dlg_scroll_thumb == null:
		return
	var track_height := dlg_scrollbar.size.y
	var range_length := dlg_scrollbar.max_value - dlg_scrollbar.min_value
	var total_length := range_length + dlg_scrollbar.page
	var full_thumb_height := track_height
	if total_length > 0.0:
		full_thumb_height = track_height * dlg_scrollbar.page / total_length
	var minimum_height := float(dlg_scrollbar.get_theme_constant("minimum_grabber_size"))
	full_thumb_height = clampf(maxf(full_thumb_height, minimum_height), 0.0, track_height)
	var travel := maxf(track_height - full_thumb_height, 0.0)
	var scroll_ratio := 0.0
	if range_length > 0.0:
		scroll_ratio = clampf((dlg_scrollbar.value - dlg_scrollbar.min_value) / range_length, 0.0, 1.0)
	var visual_height := maxf(full_thumb_height * 0.5, 2.0)
	dlg_scroll_thumb.position = Vector2(0.0, travel * scroll_ratio + (full_thumb_height - visual_height) * 0.5)
	dlg_scroll_thumb.size = Vector2(dlg_scrollbar.size.x, visual_height)
	dlg_scroll_thumb.visible = track_height > 0.0


func prepare_room_reveal() -> void:
	if dlg_text == null:
		return
	var has_history := dlg_text.get_total_character_count() > 0
	if has_history and not _last_dialogue_room_id.is_empty() and _last_dialogue_room_id != _active_dialogue_room_id:
		dlg_text.add_text("\n\n")
		_paragraph_break_pending = true
		dlg_text.visible_characters = -1
		_last_dialogue_room_id = _active_dialogue_room_id
		_last_dialogue_speaker = ""
	if has_history:
		dlg_panel.visible = true
		dlg_panel.modulate.a = 1.0
	else:
		dlg_panel.visible = false
		dlg_panel.modulate.a = 1.0
		_last_dialogue_room_id = _active_dialogue_room_id
		_last_dialogue_speaker = ""
	hide_self_talk_bubble()


func _on_dialogue_scroll_changed(value: float) -> void:
	if _programmatic_dialogue_scroll:
		return
	var scrollbar := dlg_scroll.get_v_scroll_bar()
	_follow_dialogue_tail = scrollbar.max_value <= 0.0 or value >= scrollbar.max_value - 4.0


func pointer_over_dialogue_scrollbar() -> bool:
	return dlg_scrollbar != null and dlg_scrollbar.visible and dlg_scrollbar.get_global_rect().has_point(get_viewport().get_mouse_position())


func pointer_over_dialogue() -> bool:
	return dlg_panel != null and dlg_panel.visible and dlg_panel.get_global_rect().has_point(get_viewport().get_mouse_position())


func dialogue_click_advances() -> bool:
	return _last_dialogue_speaker in ["旁白", "十七岁的他"]


func add_dialogue_blank_line() -> void:
	if dlg_text == null or dlg_text.get_total_character_count() == 0:
		return
	dlg_text.add_text("\n")
	dlg_text.visible_characters = -1
	_last_dialogue_speaker = ""
	_paragraph_break_pending = true
	_line_typing_active = false


func consume_paragraph_break() -> bool:
	var had_break := _paragraph_break_pending
	_paragraph_break_pending = false
	return had_break


func begin_continue_wait() -> void:
	_waiting_for_continue = true
	dialogue_open = true
	dlg_panel.visible = true
	show_continue_prompt()


func wait_for_auto_gap(seconds: float) -> void:
	_auto_gap_waiting = true
	_auto_gap_wait_version += 1
	var version := _auto_gap_wait_version
	dialogue_open = true
	var timer := get_tree().create_timer(seconds)
	timer.timeout.connect(_finish_auto_gap_wait.bind(version), CONNECT_ONE_SHOT)
	await auto_gap_wait_completed


func _finish_auto_gap_wait(version: int) -> void:
	if version != _auto_gap_wait_version or not _auto_gap_waiting:
		return
	_auto_gap_waiting = false
	_auto_gap_wait_version += 1
	auto_gap_wait_completed.emit()


func end_continue_wait() -> void:
	_waiting_for_continue = false
	_hide_continue_prompt()


func show_continue_prompt() -> void:
	_continue_prompt_version += 1
	var version := _continue_prompt_version
	if _continue_prompt_tween != null and _continue_prompt_tween.is_running():
		_continue_prompt_tween.kill()
	continue_prompt.visible = false
	_continue_prompt_alpha = 0.0
	var elapsed := Time.get_ticks_msec() - _continue_prompt_last_shown_ms
	var delay_ms := maxi(0, 10000 - elapsed)
	if delay_ms > 0:
		await get_tree().create_timer(float(delay_ms) / 1000.0).timeout
	if version != _continue_prompt_version or not _waiting_for_continue:
		return
	_continue_prompt_last_shown_ms = Time.get_ticks_msec()
	continue_prompt.visible = true
	_continue_prompt_tween = create_tween()
	_continue_prompt_tween.tween_property(self, "_continue_prompt_alpha", 1.0, 0.18)
	_continue_prompt_tween.tween_interval(3.0)
	_continue_prompt_tween.tween_property(self, "_continue_prompt_alpha", 0.0, 0.35)
	_continue_prompt_tween.tween_callback(func() -> void:
		if version == _continue_prompt_version:
			continue_prompt.visible = false
			if _waiting_for_continue:
				call_deferred("show_continue_prompt")
	)


func _hide_continue_prompt() -> void:
	_continue_prompt_version += 1
	if _continue_prompt_tween != null and _continue_prompt_tween.is_running():
		_continue_prompt_tween.kill()
	continue_prompt.visible = false
	_continue_prompt_alpha = 0.0


func cancel_current_dialogue() -> void:
	end_continue_wait()
	if _auto_gap_waiting:
		_finish_auto_gap_wait(_auto_gap_wait_version)
	dialogue_open = false
	hide_self_talk_bubble()
	if dlg_text != null:
		dlg_text.visible_characters = -1
	_line_typing_active = false
	text_finished.emit()
	advanced.emit()


func reset_dialogue_history() -> void:
	cancel_current_dialogue()
	dlg_text.clear()
	dlg_panel.visible = false
	dlg_panel.modulate.a = 1.0
	_shown = 0.0
	_line_typing_active = false
	_paragraph_break_pending = false
	_waiting_for_continue = false
	_auto_gap_waiting = false
	_last_dialogue_room_id = ""
	_last_dialogue_speaker = ""
	_active_dialogue_room_id = ""
	_follow_dialogue_tail = true
	_hide_continue_prompt()
	if dlg_scrollbar != null:
		dlg_scrollbar.value = 0.0


## 鼠标或按键只会在段落空行处继续；逐字播放期间不会跳过。
func advance() -> void:
	if not dialogue_open:
		return
	if _bubble_only_dialogue:
		if bubble_text.visible_characters != -1 and bubble_text.visible_characters < bubble_text.get_total_character_count():
			bubble_text.visible_characters = -1
			return
		advanced.emit()
		return
	if _auto_gap_waiting:
		_finish_auto_gap_wait(_auto_gap_wait_version)
		return
	if _waiting_for_continue:
		advanced.emit()


func _process(delta: float) -> void:
	if dialogue_open and _bubble_only_dialogue:
		_bubble_shown += delta * typing_speed
		var bubble_total := bubble_text.get_total_character_count()
		var bubble_visible := mini(int(_bubble_shown), bubble_total)
		bubble_text.visible_characters = bubble_visible
		if bubble_visible >= bubble_total:
			bubble_text.visible_characters = -1
	elif dialogue_open and dlg_text.visible_characters != -1:
		_shown += delta * typing_speed
		var total := dlg_text.get_total_character_count()
		var visible_count := mini(int(_shown), total)
		dlg_text.visible_characters = visible_count
		if bubble_panel.visible:
			bubble_text.visible_characters = mini(maxi(visible_count - _line_text_start, 0), _line_text_length)
		if visible_count >= total:
			dlg_text.visible_characters = -1
			if bubble_panel.visible:
				bubble_text.visible_characters = -1
			if _line_typing_active:
				_line_typing_active = false
				text_finished.emit()
	if dlg_scrollbar != null:
		_update_dialogue_scroll_thumb()
	if _follow_dialogue_tail and dlg_scroll != null:
		_programmatic_dialogue_scroll = true
		var scrollbar := dlg_scroll.get_v_scroll_bar()
		scrollbar.value = scrollbar.max_value
		_programmatic_dialogue_scroll = false
	if dlg_arrow:
		dlg_arrow.visible = dlg_panel.visible
		dlg_arrow.modulate.a = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 200.0)
	if continue_prompt != null:
		continue_prompt.modulate.a = dlg_arrow.modulate.a * _continue_prompt_alpha

# ------------------------------------------------------------
#  标题与状态栏
# ------------------------------------------------------------
func flash_title(text: String) -> void:
	title_label.text = Language.translate(text)
	var tw := create_tween()
	tw.tween_property(title_label, "modulate:a", 1.0, 0.5)
	tw.tween_interval(1.4)
	tw.tween_property(title_label, "modulate:a", 0.0, 0.8)


func set_room_title(text: String) -> void:
	room_title.text = Language.translate(text)


func set_room_backdrop(room_id: String) -> void:
	_active_dialogue_room_id = room_id
	var center_tone := Color("28252e")
	var edge_tone := Color("07080c")
	var glow_tone := Color("b9a17c")
	var ambient_tone := Color("fff0d6")
	var grain_strength := 0.04
	match room_id:
		"room1":
			center_tone = Color("181a20")
			edge_tone = Color("07080c")
			glow_tone = Color("8e826f")
			ambient_tone = Color("fff0d9")
			grain_strength = 0.064
			dialogue_bg_color = Color(0.075, 0.070, 0.078, 0.93)
			dialogue_border_color = Color("756e75")
		"room2":
			center_tone = Color("1c1712")
			edge_tone = Color("070605")
			glow_tone = Color("a47e54")
			ambient_tone = Color("ffe1b4")
			grain_strength = 0.068
			dialogue_bg_color = Color(0.085, 0.066, 0.052, 0.93)
			dialogue_border_color = Color("806b58")
		"room3":
			center_tone = Color("1c1418")
			edge_tone = Color("08060a")
			glow_tone = Color("9e747d")
			ambient_tone = Color("ffe0dc")
			grain_strength = 0.066
			dialogue_bg_color = Color(0.080, 0.060, 0.070, 0.93)
			dialogue_border_color = Color("826970")
		"real":
			center_tone = Color("171610")
			edge_tone = Color("060605")
			glow_tone = Color("93815f")
			ambient_tone = Color("f6ddb5")
			grain_strength = 0.036
			dialogue_bg_color = Color(0.068, 0.061, 0.046, 0.93)
			dialogue_border_color = Color("79705d")
	backdrop_material.set_shader_parameter("center_tone", Vector3(center_tone.r, center_tone.g, center_tone.b))
	backdrop_material.set_shader_parameter("edge_tone", Vector3(edge_tone.r, edge_tone.g, edge_tone.b))
	backdrop_material.set_shader_parameter("glow_tone", Vector3(glow_tone.r, glow_tone.g, glow_tone.b))
	fx_material.set_shader_parameter("ambient", 1.0)
	fx_material.set_shader_parameter("ambient_tint", Vector3(ambient_tone.r, ambient_tone.g, ambient_tone.b))
	fx_material.set_shader_parameter("grain_strength", grain_strength)
	RenderingServer.set_default_clear_color(edge_tone)
	_update_fx_visible()


func set_game_exit_enabled(enabled: bool) -> void:
	if game_exit_button != null:
		game_exit_button.disabled = not enabled


func set_game_hud_visible(visible: bool) -> void:
	if side_panel_root != null:
		side_panel_root.visible = visible


func set_world(w: String, mirror: bool = true) -> void:
	world_label.text = ""
	if not mirror:
		map_label_top.text = "！"
		map_label_top.position.y = 345
		map_label_bottom.text = ""
	elif w == "A":
		map_label_top.text = "！"
		map_label_top.position.y = 170
		map_label_bottom.text = "？"
	else:
		map_label_top.text = "？"
		map_label_top.position.y = 170
		map_label_bottom.text = "！"


func set_selection(text: String) -> void:
	# Furniture instructions are shown in the dialogue box when needed.
	pass


func set_mp3(_text: String) -> void:
	pass


func set_fragments(names: Array) -> void:
	for i in range(FRAGMENT_ORDER.size()):
		var icon: TextureRect = frag_icons[i]
		icon.modulate = Color.WHITE if names.has(FRAGMENT_ORDER[i]) else Color(0.42, 0.42, 0.48, 0.72)


# ------------------------------------------------------------
#  黑屏、闭眼、回忆效果（这些函数可以 await）
# ------------------------------------------------------------
func set_fade(a: float) -> void:
	fade_rect.modulate.a = a


func fade_to(a: float, time: float) -> void:
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(fade_rect, "modulate:a", a, time)
	await tw.finished


func eyes_close_transition(duration: float) -> void:
	eye_material.set_shader_parameter("close_amount", 0.0)
	eye_material.set_shader_parameter("blur_level", 0.0)
	eye_overlay.visible = true
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(eye_material, "shader_parameter/close_amount", 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(eye_material, "shader_parameter/blur_level", 1.4, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


func eyes_open_transition(duration: float) -> void:
	if duration <= 0.0:
		eye_material.set_shader_parameter("close_amount", 0.0)
		eye_material.set_shader_parameter("blur_level", 0.0)
		eye_overlay.visible = false
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(eye_material, "shader_parameter/close_amount", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(eye_material, "shader_parameter/blur_level", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	eye_overlay.visible = false


func eyes_close() -> void:
	eye_material.set_shader_parameter("close_amount", 0.0)
	eye_material.set_shader_parameter("blur_level", 0.0)
	eye_overlay.visible = true
	var blink_blurs: Array[float] = [0.7, 1.45, 2.4]
	var open_blurs: Array[float] = [0.22, 0.72]
	var close_times: Array[float] = [0.52, 0.68, 0.84]
	var open_times: Array[float] = [0.46, 0.58]
	var closed_holds: Array[float] = [0.18, 0.26, 0.88]
	var open_pauses: Array[float] = [0.44, 0.62]
	for i in range(3):
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(eye_material, "shader_parameter/close_amount", 1.0, close_times[i]).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(eye_material, "shader_parameter/blur_level", blink_blurs[i], close_times[i] + 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.set_parallel(false)
		tw.tween_interval(closed_holds[i])
		if i < 2:
			tw.set_parallel(true)
			tw.tween_property(eye_material, "shader_parameter/close_amount", 0.0, open_times[i]).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tw.tween_property(eye_material, "shader_parameter/blur_level", open_blurs[i], open_times[i]).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tw.set_parallel(false)
			tw.tween_interval(open_pauses[i])
		await tw.finished
func eyes_open() -> void:
	eye_material.set_shader_parameter("close_amount", 0.0)
	eye_material.set_shader_parameter("blur_level", 0.0)
	eye_overlay.visible = false


func eyes_set_closed() -> void:
	eye_material.set_shader_parameter("close_amount", 1.0)
	eye_material.set_shader_parameter("blur_level", 2.4)
	eye_overlay.visible = true


func eyes_open_reversed() -> void:
	eye_overlay.visible = true
	eye_material.set_shader_parameter("close_amount", 1.0)
	eye_material.set_shader_parameter("blur_level", 2.4)
	await get_tree().create_timer(0.88).timeout
	await _tween_eyes(0.0, 0.72, 0.84, 0.92)
	await get_tree().create_timer(0.62).timeout
	await _tween_eyes(1.0, 1.45, 0.58, 0.58)
	await get_tree().create_timer(0.26).timeout
	await _tween_eyes(0.0, 0.22, 0.68, 0.76)
	await get_tree().create_timer(0.44).timeout
	await _tween_eyes(1.0, 0.7, 0.46, 0.46)
	await get_tree().create_timer(0.18).timeout
	await _tween_eyes(0.0, 0.0, 0.52, 0.60)
	eye_overlay.visible = false


func _tween_eyes(close_amount: float, blur_level: float, close_duration: float, blur_duration: float) -> void:
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(eye_material, "shader_parameter/close_amount", close_amount, close_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(eye_material, "shader_parameter/blur_level", blur_level, blur_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


func set_recollection_color(on: bool) -> void:
	_recollection_color_active = on

func set_memory(on: bool) -> void:
	_memory_text_active = on
	fx_rect.visible = true
	var tw := create_tween()
	tw.tween_property(fx_material, "shader_parameter/sepia", 1.0 if on else 0.0, 0.8)
	await tw.finished
	_update_fx_visible()


func set_blur(amount: float, time: float) -> void:
	fx_rect.visible = true
	if time <= 0.0:
		fx_material.set_shader_parameter("blur", amount)
		_update_fx_visible()
		return
	var tw := create_tween()
	tw.tween_property(fx_material, "shader_parameter/blur", amount, time)
	await tw.finished
	_update_fx_visible()


func _update_fx_visible() -> void:
	var s: float = fx_material.get_shader_parameter("sepia")
	var b: float = fx_material.get_shader_parameter("blur")
	var ambient: float = fx_material.get_shader_parameter("ambient")
	fx_rect.visible = s > 0.001 or b > 0.001 or ambient > 0.001
