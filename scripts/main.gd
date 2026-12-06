extends Node2D
## ============================================================
##  游戏总控（挂在 Main 场景的根节点上）
##  流程：开场 → 房间 1 → 房间 2 → 房间 3 → 现实世界 → 结局
## ============================================================

const RoomScript = preload("res://scripts/room.gd")
const UIScript = preload("res://scripts/ui.gd")
const Data = preload("res://scripts/rooms_data.gd")
const Story = preload("res://scripts/story.gd")

const ROOM_SCALE := 0.9
const ROOM_CENTER := Vector2(790, 360)   # 房间窗口向右，为左侧对话记录留出空间
const WORLD_AUDIO_VOLUME_DB := -8.0
const SELECTED_SFX_BOOST_DB := 2.0
const MUSIC_REDUCTION_DB := -2.0

var ui
var room
var name_scene_room
var font: Font
var busy := false          # 正在播剧情 / 转场时为 true，玩家不能操作
var finishing := false
var ending := false
var return_to_menu_active := false
var game_flow_serial := 0
var shift_unlocked := false
var fragments: Array = []
var push_fail_count := 0
var shift_hint_touched_furniture: Array[String] = []
var shown_key_hints: Dictionary = {}
var player_name := ""

var music: AudioStreamPlayer
var sfx: AudioStreamPlayer
var ambience: AudioStreamPlayer
var typing_sfx: AudioStreamPlayer
var keyboard_typing_stream: AudioStreamWAV
var current_ambience := ""
var current_song := 0
var song_name := ""
var song_started_at := 0
var loop_all := false


func _ready() -> void:
	_setup_window()
	_setup_input()
	_setup_audio()
	font = _load_font()
	ui = UIScript.new()
	add_child(ui)
	ui.build(font)
	ui.set_content_scale(1.0)
	ui.set_game_hud_visible(false)
	ui.return_to_name_requested.connect(_return_to_name)
	ui.exit_requested.connect(_quit_game)
	_start_game()


# ------------------------------------------------------------
#  基础设置：画面大小、按键、声音、字体
# ------------------------------------------------------------
func _setup_window() -> void:
	var win := get_window()
	win.content_scale_size = Vector2i(1280, 720)
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.mode = Window.MODE_FULLSCREEN
	RenderingServer.set_default_clear_color(Color("16161c"))


## 按键在这里用代码注册，不用去 Project Settings → Input Map 手动加
func _setup_input() -> void:
	_bind("move_up", [KEY_W, KEY_UP])
	_bind("move_down", [KEY_S, KEY_DOWN])
	_bind("move_left", [KEY_A, KEY_LEFT])
	_bind("move_right", [KEY_D, KEY_RIGHT])
	_bind("interact", [KEY_E, KEY_SPACE])
	_bind("highlight", [KEY_ALT])
	_bind("flip", [KEY_SHIFT])
	_bind("rotate", [KEY_R])
	_bind("reset", [KEY_BACKSPACE])
	_bind("cancel", [KEY_ESCAPE])
	_bind("advance", [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_E])
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("advance", mb)


func _bind(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _setup_audio() -> void:
	# 建一条叫 World 的音频总线，带一个低通滤波（回忆时打开，声音像隔着一堵墙）
	var idx := AudioServer.get_bus_index("World")
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "World")
		AudioServer.set_bus_send(idx, "Master")
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 700.0
		AudioServer.add_bus_effect(idx, lp)
	AudioServer.set_bus_effect_enabled(idx, 0, false)
	AudioServer.set_bus_volume_db(idx, WORLD_AUDIO_VOLUME_DB)
	music = _new_player()
	sfx = _new_player()
	ambience = _new_player()
	typing_sfx = _new_player()
	var keyboard_stream := _load_audio("keyboard_typing")
	if keyboard_stream is AudioStreamWAV:
		keyboard_typing_stream = keyboard_stream
		keyboard_typing_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		keyboard_typing_stream.loop_begin = 0
		keyboard_typing_stream.loop_end = roundi(keyboard_typing_stream.get_length() * keyboard_typing_stream.mix_rate)
	music.finished.connect(_on_music_finished)


func _new_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "World"
	add_child(p)
	return p


## 找 res://audio/名字.ogg / .mp3 / .wav，找不到就返回 null（游戏照样能跑，只是没声音）
func _load_audio(n: String) -> AudioStream:
	for ext in [".ogg", ".mp3", ".wav"]:
		var path: String = "res://audio/" + n + ext
		if ResourceLoader.exists(path):
			return load(path)
	return null


## 有 res://fonts/main.ttf（或 .otf）就用它，没有就用 Godot 自带字体
func _play_ambience(n: String) -> void:
	if ambience == null:
		return
	if current_ambience == n and ambience.playing:
		return
	var stream := _load_audio(n)
	if stream == null:
		_stop_ambience()
		return
	stream.set("loop", true)
	current_ambience = n
	ambience.stream = stream
	ambience.play()


func _stop_ambience() -> void:
	current_ambience = ""
	if ambience != null:
		ambience.stop()


func _room_ambience_name(room_id: String) -> String:
	match room_id:
		"room1":
			return "amb_room1"
		"room2":
			return "amb_room2"
		"room3":
			return "amb_room3"
		"real":
			return "amb_real"
	return ""


func _start_typing_sfx() -> void:
	if typing_sfx == null or keyboard_typing_stream == null or typing_sfx.playing:
		return
	typing_sfx.stream = keyboard_typing_stream
	typing_sfx.volume_db = SELECTED_SFX_BOOST_DB
	typing_sfx.play()


func _stop_typing_sfx() -> void:
	if typing_sfx != null and typing_sfx.playing:
		typing_sfx.stop()


func _load_font() -> Font:
	for path in ["res://fonts/main.ttf", "res://fonts/main.otf"]:
		if ResourceLoader.exists(path):
			return load(path)
	return null


# ------------------------------------------------------------
#  声音
# ------------------------------------------------------------
func play_song(n: int, loop: bool = true) -> void:
	if n < 1 or n > Story.SONG_NAMES.size():
		return
	current_song = n
	song_name = Story.SONG_NAMES[n - 1]
	song_started_at = Time.get_ticks_msec()
	var s := _load_audio("song%d" % n)
	if s == null:
		music.stop()
		return
	s.set("loop", loop)
	music.stream = s
	music.volume_db = MUSIC_REDUCTION_DB
	music.play()


func stop_song() -> void:
	loop_all = false
	current_song = 0
	music.stop()
	ui.set_mp3("")


func _on_music_finished() -> void:
	if loop_all:
		play_song(current_song % 3 + 1, false)


func play_sfx(n: String) -> void:
	var s := _load_audio(n)
	if s != null:
		sfx.stream = s
		sfx.volume_db = SELECTED_SFX_BOOST_DB if n in ["eyes", "keyboard", "step", "push", "bump"] else 0.0
		sfx.play()


func _set_lowpass(on: bool) -> void:
	var idx := AudioServer.get_bus_index("World")
	if idx != -1:
		AudioServer.set_bus_effect_enabled(idx, 0, on)


func _process(_delta: float) -> void:
	if ui != null and ui.is_text_typing():
		_start_typing_sfx()
	else:
		_stop_typing_sfx()
	if current_song > 0:
		var t: float
		if music.playing:
			t = music.get_playback_position()
		else:
			t = (Time.get_ticks_msec() - song_started_at) / 1000.0
			# 没有音乐文件时，每首“假装”放 3 分钟
			if loop_all and t > 180.0:
				play_song(current_song % 3 + 1, false)
		ui.set_mp3("%s   %d:%02d" % [song_name, floori(t / 60.0), int(t) % 60])


# ------------------------------------------------------------
#  流程
# ------------------------------------------------------------
func _start_game() -> void:
	var flow_serial := game_flow_serial
	busy = true
	ui.set_game_exit_enabled(false)
	ui.set_fade(1.0)
	ui.set_fragments(fragments)
	await ui.play_startup_splash()
	if flow_serial != game_flow_serial:
		return
	ui.set_fade(0.0)
	player_name = await ui.ask_player_name()
	if flow_serial != game_flow_serial:
		return
	_show_name_scene_background()
	ui.set_fade(0.0)
	ui.set_game_hud_visible(true)
	ui.set_game_exit_enabled(true)
	await play_event("intro")
	if flow_serial != game_flow_serial:
		return
	await _enter_room("room1")


func _show_name_scene_background() -> void:
	if name_scene_room != null:
		return
	ui.set_room_backdrop("real")
	name_scene_room = RoomScript.new()
	name_scene_room.font = font
	name_scene_room.position = ROOM_CENTER + ui.content_offset
	name_scene_room.scale = Vector2.ONE * ROOM_SCALE
	var background_config: Dictionary = Data.get_room("real")
	background_config["mp3_blink"] = false
	name_scene_room.setup(background_config, false)
	name_scene_room.input_enabled = false
	add_child(name_scene_room)


func _return_to_name() -> void:
	if return_to_menu_active or ending:
		return
	return_to_menu_active = true
	game_flow_serial += 1
	var flow_serial := game_flow_serial
	busy = true
	finishing = true
	ui.set_game_exit_enabled(false)
	ui.reset_dialogue_history()
	if room != null:
		room.input_enabled = false
		room.queue_free()
		room = null
	if name_scene_room != null:
		name_scene_room.queue_free()
		name_scene_room = null
	stop_song()
	_stop_ambience()
	shown_key_hints.clear()
	shift_unlocked = false
	fragments.clear()
	push_fail_count = 0
	shift_hint_touched_furniture.clear()
	ending = false
	ui.set_fragments(fragments)
	ui.set_room_title("")
	ui.set_world("A", false)
	ui.set_game_hud_visible(false)
	ui.set_room_backdrop("room1")
	ui.set_fade(0.0)
	player_name = await ui.ask_player_name()
	if flow_serial != game_flow_serial:
		return
	_show_name_scene_background()
	ui.set_fade(0.0)
	ui.set_game_hud_visible(true)
	finishing = false
	busy = true
	return_to_menu_active = false
	ui.set_game_exit_enabled(true)
	await play_event("intro")
	if flow_serial != game_flow_serial:
		return
	await _enter_room("room1")


func _quit_game() -> void:
	get_tree().quit()


func _enter_room(id: String, blink_started_ms: int = -1, reversed_eye_transition: bool = false) -> void:
	var flow_serial := game_flow_serial
	var blink_transition := blink_started_ms >= 0
	var covered_transition := blink_transition or reversed_eye_transition
	busy = true
	ui.set_room_backdrop(id)
	var room_ambience := _room_ambience_name(id)
	if room_ambience.is_empty():
		_stop_ambience()
	else:
		_play_ambience(room_ambience)
	ui.set_game_exit_enabled(false)
	finishing = false
	ui.set_fade(0.0 if covered_transition else 1.0)
	if covered_transition:
		ui.eyes_set_closed()
	else:
		ui.eyes_open()
	ui.set_selection("")
	if room != null:
		room.queue_free()
		room = null
	if name_scene_room != null:
		name_scene_room.queue_free()
		name_scene_room = null
	var cfg: Dictionary = Data.get_room(id)
	room = RoomScript.new()
	room.font = font
	room.position = ROOM_CENTER + ui.content_offset
	room.scale = Vector2.ONE * ROOM_SCALE
	room.setup(cfg, shift_unlocked)
	add_child(room)
	room.push_failed.connect(_on_push_failed)
	room.item_interacted.connect(_on_item_interacted)
	room.mp3_interacted.connect(_on_mp3)
	room.intro_reached.connect(_on_intro_reached)
	room.flipped.connect(_on_flipped)
	room.flip_refused.connect(_on_flip_refused)
	room.layout_solved.connect(_on_layout_solved)
	room.selection_changed.connect(func(t: String) -> void:
		if not t.is_empty():
			_show_selection_hint(t)
	)
	room.hint_requested.connect(_show_room_hint)
	room.sfx_requested.connect(play_sfx)
	push_fail_count = 0
	shift_hint_touched_furniture.clear()

	ui.set_room_title("")
	ui.set_world("A", room.is_mirror())
	ui.set_game_hud_visible(true)
	ui.set_blur(0.0 if covered_transition else 4.0, 0.0)
	ui.prepare_room_reveal()
	if reversed_eye_transition:
		await ui.eyes_open_reversed()
	elif blink_transition:
		ui.set_fade(0.0)
		var elapsed := float(Time.get_ticks_msec() - blink_started_ms) / 1000.0
		await ui.eyes_open_transition(maxf(0.0, 2.0 - elapsed))
	else:
		await ui.fade_to(0.0, 1.2)
		await ui.set_blur(0.0, 1.2)
	if flow_serial != game_flow_serial:
		return
	await play_event(_ev("wake"))
	if flow_serial != game_flow_serial:
		return
	_release()


func _release() -> void:
	if ending or finishing:
		return
	busy = false
	ui.set_game_exit_enabled(true)
	if room != null:
		room.input_enabled = true


func _ev(key: String) -> String:
	if room == null:
		return ""
	var evs: Dictionary = room.cfg.get("events", {})
	return evs.get(key, "")


## 播放 story.gd 里的一个事件（会等玩家一句句翻完）
func play_event(id: String) -> void:
	if id == "":
		return
	if not Story.EVENTS.has(id):
		push_warning("story.gd 里找不到事件：" + id)
		return
	busy = true
	ui.set_game_exit_enabled(not finishing and not ending)
	var flow_serial := game_flow_serial
	if room != null:
		room.input_enabled = not finishing and not ending
	var auto_gap_pending := false
	for line in Story.EVENTS[id]:
		var source_line: String = String(line)
		var s: String = source_line
		if not source_line.begins_with("@"):
			var separator := source_line.find("|")
			if separator == -1:
				s = Language.translate(source_line)
			else:
				var speaker := source_line.substr(0, separator)
				var line_text := Language.translate(source_line.substr(separator + 1))
				s = speaker + "|" + line_text
		s = s.replace("{player}", player_name)
		if s.begins_with("@"):
			var command_added_text: bool = await _run_command(s.substr(1).strip_edges(), auto_gap_pending)
			if flow_serial != game_flow_serial:
				ui.hide_dialogue()
				return
			if command_added_text:
				auto_gap_pending = true
			if finishing:
				ui.hide_dialogue()
				return
		else:
			var who := "旁白"
			var text := s
			var bar := s.find("|")
			if bar != -1:
				who = s.substr(0, bar)
				text = s.substr(bar + 1)
			await _show_story_line(who, text, auto_gap_pending)
			if flow_serial != game_flow_serial:
				ui.hide_dialogue()
				return
			auto_gap_pending = true
			if finishing:
				ui.hide_dialogue()
				return
			if room != null and not finishing and not ending:
				room.input_enabled = true
	ui.hide_dialogue()
	if room != null and not finishing and not ending:
		room.input_enabled = true


func _show_story_line(who: String, text: String, wait_for_auto_gap: bool = false) -> void:
	if ui.consume_paragraph_break():
		ui.begin_continue_wait()
		await ui.advanced
		ui.end_continue_wait()
		if finishing:
			return
	elif wait_for_auto_gap:
		await ui.wait_for_auto_gap(4.0)
		if finishing:
			return
	if room != null:
		room.input_enabled = not finishing and not ending and who != "自语"
	if who == "自语" and room != null:
		ui.show_self_talk(text, room)
		await ui.advanced
		ui.hide_self_talk_bubble()
		return
	ui.show_line(who, text)
	await ui.text_finished


func _run_command(cmd: String, wait_for_auto_gap: bool = false) -> bool:
	var sp := cmd.find(" ")
	var c: String = cmd if sp == -1 else cmd.substr(0, sp)
	var arg: String = "" if sp == -1 else cmd.substr(sp + 1).strip_edges()
	match c:
		"blank":
			ui.add_dialogue_blank_line()
		"recollection_color_on":
			ui.set_recollection_color(true)
		"recollection_color_off":
			ui.set_recollection_color(false)
		"memory_on":
			_set_lowpass(true)
			await ui.set_memory(true)
		"memory_off":
			_set_lowpass(false)
			await ui.set_memory(false)
		"song":
			loop_all = false
			play_song(int(arg))
		"song_stop":
			stop_song()
		"songs_loop":
			loop_all = true
			play_song(1, false)
		"mp3":
			ui.set_mp3(arg)
		"sfx":
			play_sfx(arg)
		"ambience":
			_play_ambience(arg)
		"ambience_stop":
			_stop_ambience()
		"fragment":
			if not fragments.has(arg):
				fragments.append(arg)
			ui.set_fragments(fragments)
			play_sfx("fragment")
		"ghost_show":
			if room != null:
				room.ghost_visible = true
		"ghost_hide":
			if room != null:
				room.ghost_visible = false
		"wait":
			await get_tree().create_timer(float(arg)).timeout
		"fade_out":
			await ui.fade_to(1.0, 1.0)
		"fade_in":
			await ui.fade_to(0.0, 1.0)
		"eyes_close":
			ui.begin_continue_wait()
			await ui.advanced
			ui.end_continue_wait()
			if finishing:
				return false
			play_sfx("eyes")
			await ui.eyes_close()
		"hint":
			var hint_key := _input_hint_key(arg)
			if not hint_key.is_empty() and shown_key_hints.has(hint_key):
				return false
			if not hint_key.is_empty():
				shown_key_hints[hint_key] = true
			await _show_story_line("提示", arg, wait_for_auto_gap)
			return true
		"unlock_shift":
			shift_unlocked = true
			if room != null:
				room.shift_unlocked = true
		_:
			push_warning("未知命令：@" + c)
	return false


func _input_hint_key(text: String) -> String:
	var normalized := text.to_lower()
	if normalized.contains("shift"):
		return "shift"
	if normalized.contains("alt"):
		return "alt"
	if normalized.contains("wasd"):
		return "wasd"
	if normalized.contains("按 e") or normalized.contains("按e"):
		return "e"
	if normalized.contains("按 r") or normalized.contains("按r"):
		return "r"
	return ""


# ------------------------------------------------------------
#  房间发来的事件
# ------------------------------------------------------------
func _on_intro_reached() -> void:
	if busy:
		room.intro_done = false   # 等会儿再触发
		return
	await play_event(_ev("intro"))
	_release()


func _show_room_hint(text: String) -> void:
	if busy:
		return
	busy = true
	ui.set_game_exit_enabled(false)
	if room != null:
		room.input_enabled = not finishing and not ending
	ui.show_line("提示", text)
	await ui.text_finished
	ui.hide_dialogue()
	_release()


func _show_selection_hint(text: String) -> void:
	var hint_key := "selection:" + text
	if shown_key_hints.has(hint_key):
		return
	shown_key_hints[hint_key] = true
	_show_room_hint(text)


func _on_push_failed(fid: String, world: String, locked: bool) -> void:
	if busy:
		return
	if locked:
		await play_event("locked")
	else:
		await play_event("push_fail")
		push_fail_count += 1
		if world == "A" and room.is_mirror() and not room.visited_b:
			if not shift_unlocked:
				var required: Array = room.cfg.get("shift_hint_after_furniture", [])
				if not required.is_empty():
					if required.has(fid) and not shift_hint_touched_furniture.has(fid):
						shift_hint_touched_furniture.append(fid)
					var all_touched: bool = true
					for required_fid in required:
						if not shift_hint_touched_furniture.has(required_fid):
							all_touched = false
							break
					if all_touched:
						await play_event(_ev("shift_hint"))
				elif fid == room.cfg.get("shift_hint_on", "") or push_fail_count >= 2:
					await play_event(_ev("shift_hint"))
			elif shift_unlocked and push_fail_count == 1:
				await play_event("flip_hint")
	_release()


func _on_flipped(w: String) -> void:
	ui.set_world(w, true)
	if busy:
		return
	if w == "B" and not room.visited_b:
		room.visited_b = true
		var e := _ev("first_b")
		if e != "":
			await play_event(e)
			_release()


func _on_flip_refused() -> void:
	if busy:
		return
	await play_event("real_no_flip")
	_release()


func _on_mp3() -> void:
	if busy:
		return
	if room != null and room.cfg.get("id", "") == "real":
		return
	var e := _ev("mp3")
	if e == "":
		return
	await play_event(e)
	_release()


func _on_item_interacted(it: Dictionary) -> void:
	if busy or it["done"]:
		return
	if it.get("world", "B") != room.world:
		await play_event("item_in_mirror")
		_release()
		return
	it["done"] = true
	play_sfx("pickup")
	await play_event(it.get("event", ""))
	await play_event(it.get("after", ""))
	room.mark_item_done()
	if room.cfg.get("ending", false):
		await _show_ending()
		return
	if _requires_layout_for_exit() and not room.is_solved():
		await play_event(_ev("need_layout"))
		_release()
	else:
		await _finish_room()


func _on_layout_solved() -> void:
	if room == null or not room.item_done or not room.is_solved():
		return
	await _finish_room()


func _finish_room() -> void:
	if finishing:
		return
	if room == null:
		return
	if _requires_layout_for_exit() and (not room.item_done or not room.is_solved()):
		_release()
		return
	finishing = true
	busy = true
	room.input_enabled = false
	ui.set_selection("")
	if ui.dialogue_open:
		ui.cancel_current_dialogue()
	await get_tree().create_timer(1.0).timeout
	play_sfx("solved")
	await play_event(_ev("exit"))
	var id: String = room.cfg.get("id", "")
	var idx: int = Data.ORDER.find(id)
	var next_id := "real"
	if idx != -1 and idx + 1 < Data.ORDER.size() and fragments.size() < 3:
		next_id = Data.ORDER[idx + 1]
	if next_id == "real":
		await play_event("last_room_end")
	var use_room_blink := Data.ORDER.has(id) and Data.ORDER.has(next_id)
	var use_reversed_ending_blink: bool = not Data.ORDER.is_empty() and id == Data.ORDER.back() and next_id == "real"
	if use_reversed_ending_blink:
		play_sfx("eyes")
		await ui.eyes_close_transition(0.7)
		stop_song()
		await _enter_room(next_id, -1, true)
	elif use_room_blink:
		var blink_started_ms := Time.get_ticks_msec()
		play_sfx("eyes")
		await ui.eyes_close_transition(0.7)
		stop_song()
		await _enter_room(next_id, blink_started_ms)
	else:
		await ui.fade_to(1.0, 1.4)
		stop_song()
		await _enter_room(next_id)


func _requires_layout_for_exit() -> bool:
	if room == null:
		return false
	var room_id := String(room.cfg.get("id", ""))
	return bool(room.cfg.get("require_layout", false)) or Data.ORDER.has(room_id)


func _set_world_audio_volume(volume_db: float, bus_index: int) -> void:
	if bus_index >= 0:
		AudioServer.set_bus_volume_db(bus_index, volume_db)


func _stop_ending_audio() -> void:
	stop_song()
	_stop_ambience()
	if sfx != null:
		sfx.stop()
	_stop_typing_sfx()


func _fade_ending_audio() -> void:
	var bus_index := AudioServer.get_bus_index("World")
	if bus_index == -1:
		_stop_ending_audio()
		return
	var audio_tween := create_tween()
	audio_tween.tween_method(_set_world_audio_volume.bind(bus_index), AudioServer.get_bus_volume_db(bus_index), -60.0, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	audio_tween.tween_callback(_stop_ending_audio)


func _show_ending() -> void:
	ending = true
	busy = true
	room.input_enabled = false
	room.scale = Vector2.ONE * ROOM_SCALE
	_fade_ending_audio()
	await ui.play_ending_splash()
	get_tree().quit()


# ------------------------------------------------------------
#  对话翻页 / 结局按键 / 测试用跳关
# ------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if ui != null and ui.dialogue_open and event.is_action_pressed("advance"):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if ui.self_talk_bubble_active():
				if room != null and room.pointer_over_game_window():
					ui.dismiss_self_talk_bubble()
					get_viewport().set_input_as_handled()
					return
				if not ui.pointer_over_dialogue():
					return
			if ui.pointer_over_dialogue_scrollbar():
				return
			if not ui.pointer_over_dialogue():
				return
		get_viewport().set_input_as_handled()
		ui.advance()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if ending:
		if event.physical_keycode == KEY_ESCAPE:
			get_tree().quit()
		return
	# F2：直接跳到下一个房间（只为了测试，做完可以删掉）
	if event.physical_keycode == KEY_F2 and not busy and room != null and room.cfg.get("id", "") != "real":
		_finish_room()
