extends RefCounted
## ============================================================
##  房间数据（改关卡只需要改这个文件）
## ============================================================
##  坐标规则：每个房间是 20 列 × 10 行的格子。
##  左上角格子是 (0, 0)，x 往右变大，y 往下变大。
##
##  rect(x, y, 宽, 高)            → 一块长方形格子
##  格子点 Vector2i(x, y)         → 格子的“角”，不是格子本身。
##     例：书柜原来在第 17~19 列、第 6~9 行，
##         它的左下角就是格子点 (17, 10)。
##  pivot（红点）                 → 家具旋转时绕着转的那个格子点
##  rot_points（蓝点）            → 红点必须停在其中一个蓝点上，才能按 R 旋转
##  rot_dir                       → 1 = 顺时针转，-1 = 逆时针转（再按一次 R 会转回来）
##  axes                          → "x" 只能左右推，"y" 只能上下推，"xy" 都可以
##  targets                       → 正确摆放的位置（可以给多个，摆到任意一个都算对）
## ============================================================

const COLS := 20
const ROWS := 10

## 房间顺序：房间 1 → 房间 2 → 房间 3 → 现实世界
const ORDER := ["room1", "room2", "room3"]


static func rect(x: int, y: int, w: int, h: int) -> Array:
	var out: Array = []
	for j in range(h):
		for i in range(w):
			out.append(Vector2i(x + i, y + j))
	return out


## 一排格子点（蓝点），从 x_from 到 x_to，都在同一个 y 上
static func points_row(x_from: int, x_to: int, y: int) -> Array:
	var out: Array = []
	for x in range(x_from, x_to + 1):
		out.append(Vector2i(x, y))
	return out


static func get_room(id: String) -> Dictionary:
	match id:
		"room1":
			return _room1()
		"room2":
			return _room2()
		"room3":
			return _room3()
		"real":
			return _real()
	push_error("找不到房间：" + id)
	return {}


## ------------------------------------------------------------
## 房间 1：自己的房间 —— 完整的家具华容道（按你画的 3 张格子图）
## ------------------------------------------------------------
static func _room1() -> Dictionary:
	return {
		"id": "room1",
		"title": "房间 1 · 自己的房间",
		"mirror": true,
		"start": Vector2i(7, 2),             # 玩家（2×2）的左上角
		"door": rect(11, 9, 4, 1),
		"floor_texture": "res://assets/rooms/room1/floor_aged.png",
		"floor_texture_tile": false,
		"hide_grid": true,
		"decorations": [{"texture": "res://assets/rooms/room1/rug_updated.png", "cells": rect(6, 2, 3, 4), "scale": 1.5, "offset": Vector2(-0.4, 0)}],
		"intro_delay_seconds": 10.0,        # 玩家进入可操作状态后停留十秒触发“对话 1”
		"require_layout": true,              # 必须把家具摆对才能离开
		"shift_hint_after_furniture": ["shelf", "desk", "bed"], # 三件家具都交互过才提示翻转
		"furniture": [
			{
				"id": "bed", "name": "床",
				"cells": rect(0, 0, 6, 8),
				"color": Color("9fd1cf"),
				"texture": "res://assets/rooms/room1/bed_hd.png",
				"movable": true, "axes": "y",
				"locked_until_item": true,
				"move_offsets": [Vector2i(0, 1), Vector2i(0, 2)],
				"targets": [rect(0, 2, 6, 8)],
			},
			{
				"id": "bedside", "name": "床头柜\n(MP3)",
				"cells": rect(7, 0, 2, 2),
				"color": Color("d6d6d6"),
				"texture": "res://assets/rooms/room1/mp3_table.png",
				"mp3_texture": "res://assets/rooms/common/mp3_player.png",
				"mp3_texture_resolution_scale": 16.0,
				"movable": false, "is_mp3": true,
			},
			{
				"id": "desk", "name": "书桌",
				"cells": rect(13, 0, 6, 3) + rect(15, 3, 2, 1),
				"color": Color("f6c48f"),
				"texture": "res://assets/rooms/room1/desk.png",
				"movable": true, "axes": "xy",
				"locked_until_item": true,
				# 每次只移动一格，可向上下左右四个方向平移；每个停靠点只能旋转一次。
				"step_movement": true,
				"move_offsets": [],
				"pivot": Vector2i(16, 3),            # 红点：旋转后仍在房间边界内
				"rot_dir": 1,                        # 顺时针
				"rot_points": [],                     # 每个平移位置各允许旋转一次
				"first_trigger_offset": Vector2i(-4, 3), # 首次触发点旋转后即为正确目标
				"targets": [rect(12, 3, 3, 6) + rect(11, 5, 1, 2)],
			},
			{
				"id": "shelf", "name": "书柜",
				"cells": rect(17, 6, 3, 4),
				"color": Color("cfe39a"),
				"texture": "res://assets/rooms/room1/bookshelf_pixel.png",
				"stretch_texture": true,
				"movable": true, "axes": "x",
				"move_offsets": [Vector2i(-1, 0), Vector2i(-2, 0)],
				
				"targets": [rect(15, 6, 3, 4)],
			},
		],
		"items": [
			{
				"id": "uniform", "name": "校服",
				"cells": rect(18, 8, 2, 2),          # 藏在书柜下面，推开书柜才看得见
				"world": "B",
				"color": Color("8fa3c9"),
				"texture": "res://assets/rooms/room1/uniform_fill.png",
				"event": "r1_uniform",
				"after": "r1_ghost",
			},
		],
		"events": {
			"wake": "r1_wake",
			"intro": "r1_intro",
			"shift_hint": "r1_shift_hint",
			"first_b": "r1_first_b",
			"mp3": "r1_mp3",
			"need_layout": "r1_bed",
			"exit": "r1_exit",
		},
	}


## ------------------------------------------------------------
## 房间 2：高中宿舍 —— 把下铺铁床往上推，床底露出饼干盒
## 使用现有格子房间素材组织宿舍空间。
## ------------------------------------------------------------
static func _room2() -> Dictionary:
	return {
		"id": "room2",
		"title": "房间 2 · 高中宿舍",
		"mirror": true,
		"start": Vector2i(7, 2),
		"door": rect(11, 9, 4, 1),
		"floor_texture": "res://assets/rooms/room2/floor_aged.png",
		"floor_texture_tile": false,
		"hide_grid": true,
		"decorations": [{"texture": "res://assets/rooms/room2/rug.png", "cells": rect(6, 2, 3, 4), "scale": 1.5, "offset": Vector2(-0.4, 0)}],
		"intro_zone": [],
		"intro_after_steps": 2,              # 走两步后触发“对话 1”
		"require_layout": true,              # 必须先交互关键物，再将可移动家具摆到正确位置
		"furniture": [
			{
				"id": "bunk", "name": "下铺铁床",
				"cells": rect(0, 2, 6, 8),
				"color": Color("a9b8c9"),
				"texture": "res://assets/rooms/room2/bed_hd.png",
				"movable": true, "axes": "y",
				"move_offsets": [Vector2i(0, -1), Vector2i(0, -2)],
				"targets": [rect(0, 0, 6, 8)],
			},
			{
				"id": "bedside", "name": "小柜\n(MP3)",
				"cells": rect(7, 0, 2, 2),
				"color": Color("d6d6d6"),
				"texture": "res://assets/rooms/room2/mp3_table.png",
				"mp3_texture": "res://assets/rooms/common/mp3_player.png",
				"mp3_texture_resolution_scale": 16.0,
				"movable": false, "is_mp3": true,
			},
			{
				"id": "desk", "name": "书桌",
				"cells": rect(11, 3, 6, 3) + rect(13, 6, 2, 1),
				"color": Color("c9b79c"),
				"texture": "res://assets/rooms/room2/desk.png",
				"movable": true, "axes": "x",
				"move_offsets": [Vector2i(1, 0), Vector2i(2, 0)],
				"targets": [rect(13, 3, 6, 3) + rect(15, 6, 2, 1)],
			},
			{
				"id": "locker", "name": "铁皮柜",
				"cells": rect(15, 6, 3, 4),
				"color": Color("b7c7a5"),
				"texture": "res://assets/rooms/room2/bookshelf_pixel.png",
				"movable": true, "axes": "x",
				"move_offsets": [Vector2i(1, 0), Vector2i(2, 0)],
				"targets": [rect(17, 6, 3, 4)],
			},
		],
		"items": [
			{
				"id": "tin_box", "name": "饼干盒",
				"cells": rect(2, 8, 3, 2),
				"world": "B",
				"color": Color("c8a46a"),
				"texture": "res://assets/rooms/room2/cards_simplified.png",
				"texture_scale": 0.8,
				"event": "r2_cards",
				"after": "r2_end",
			},
		],
		"events": {
			"wake": "r2_wake",
			"intro": "r2_intro",
			"first_b": "r2_song2",
			"mp3": "r2_mp3",
			"need_layout": "layout_incomplete",
		},
	}


## ------------------------------------------------------------
## 房间 3：红美的房间 —— 把书桌往左推，露出抽屉里的照片
## ------------------------------------------------------------
static func _room3() -> Dictionary:
	return {
		"id": "room3",
		"title": "房间 3 · 红美的房间",
		"mirror": true,
		"start": Vector2i(7, 2),
		"door": rect(11, 9, 4, 1),
		"floor_texture": "res://assets/rooms/room3/floor_aged.png",
		"floor_texture_tile": false,
		"hide_grid": true,
		"decorations": [{"texture": "res://assets/rooms/room3/rug.png", "cells": rect(6, 2, 3, 4), "scale": 1.5, "offset": Vector2(-0.4, 0)}],
		"intro_zone": [],
		"intro_after_steps": 2,
		"require_layout": true,
		"furniture": [
			{
				"id": "bed", "name": "床",
				"cells": rect(0, 0, 6, 8),
				"color": Color("f2c6cf"),
				"texture": "res://assets/rooms/room3/bed_hd.png",
				"movable": true, "axes": "y",
				"move_offsets": [Vector2i(0, 1), Vector2i(0, 2)],
				"targets": [rect(0, 2, 6, 8)],
			},
			{
				"id": "bedside", "name": "小柜\n(MP3)",
				"cells": rect(7, 0, 2, 2),
				"color": Color("d6d6d6"),
				"texture": "res://assets/rooms/room3/mp3_table.png",
				"mp3_texture": "res://assets/rooms/common/mp3_player.png",
				"mp3_texture_resolution_scale": 16.0,
				"movable": false, "is_mp3": true,
			},
			{
				"id": "desk", "name": "书桌",
				"cells": rect(13, 3, 7, 3) + rect(15, 6, 2, 1),
				"color": Color("f6c48f"),
				"texture": "res://assets/rooms/room3/desk.png",
				"stretch_texture": true,
				"movable": true, "axes": "x",
				"move_offsets": [Vector2i(-1, 0), Vector2i(-3, 0)],
				"targets": [rect(10, 3, 7, 3) + rect(12, 6, 2, 1)],
			},
			{
				"id": "shelf", "name": "书架",
				"cells": rect(17, 6, 3, 4),
				"color": Color("cfe39a"),
				"texture": "res://assets/rooms/room3/bookshelf_pixel.png",
				"movable": true, "axes": "x",
				"move_offsets": [Vector2i(-1, 0), Vector2i(-2, 0)],
				"targets": [rect(16, 6, 3, 4)],
			},
		],
		"items": [
			{
				"id": "photo", "name": "合照",
				"cells": rect(17, 3, 3, 2),
				"world": "B",
				"color": Color("e9e2d0"),
				"texture": "res://assets/rooms/room3/photo_worn.png",
				"texture_scale": 0.75,
				"event": "r3_photo",
				"after": "r3_end",
			},
		],
		"events": {
			"wake": "r3_wake",
			"intro": "r3_intro",
			"mp3": "r3_song3",
			"need_layout": "layout_incomplete",
		},
	}


## ------------------------------------------------------------
## 真正的现实世界：只有一个房间，没有镜像
## ------------------------------------------------------------
static func _real() -> Dictionary:
	return {
		"id": "real",
		"title": "现实",
		"mirror": false,
		"ending": true,
		"mp3_blink": true,
		"start": Vector2i(8, 6),
		"floor_texture": "res://assets/rooms/real/floor_lit.png",
		"floor_texture_tile": false,
		"hide_grid": true,
		"door": rect(7, 9, 4, 1),
		"intro_zone": [],
		"intro_after_steps": 0,
		"require_layout": false,
		"furniture": [],
		"decorations": [
			{"texture": "res://assets/rooms/real/sofa.png", "cells": rect(0, 0, 8, 4), "scale": 1.08},
			{"texture": "res://assets/rooms/real/tv.png", "cells": rect(8, 1, 4, 4)},
			{"texture": "res://assets/rooms/real/trash.png", "cells": rect(16, 0, 3, 3)},
			{"texture": "res://assets/rooms/real/cooker.png", "cells": rect(11, 7, 2, 2), "scale": 1.05},
			{"texture": "res://assets/rooms/real/side_table.png", "cells": rect(0, 4, 4, 3), "scale": 1.08},
			{"texture": "res://assets/rooms/real/long_table.png", "cells": rect(13, 6, 6, 3), "scale": 1.04},
			{"texture": "res://assets/rooms/real/badge.png", "cells": rect(16, 6, 2, 2), "scale": 0.85},
		],
		"items": [
			{
				"id": "mp3", "name": "MP3",
				"cells": rect(15, 7, 2, 2),
				"world": "A",
				"color": Color("7a7ad6"),
				"texture": "res://assets/rooms/common/mp3_player.png",
				"texture_scale": 1.2,
				"interaction_cells": rect(14, 6, 4, 3),
				"event": "real_mp3",
				"after": "",
			},
		],
		"events": {
			"wake": "real_wake",
		},
	}
