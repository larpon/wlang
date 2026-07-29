// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import strings
$import strconv

struct Tune {
	// Flight
	turn_repeat              f32 = 0.1
	thrust_accel             f32 = 29.0
	gravity_accel            f32 = 53.0
	drag_coeff               f32 = 0.0029

	stall_speed              f32 = 20.0
	max_speed                f32 = 145.0
	stall_drag               f32 = 1.1

	// Takeoff
	takeoff_speed            f32 = 80.0
	ground_accel             f32 = 41.0
	ground_drag              f32 = 0.9
	move_rev                 f32 = 3.0

	plane_start_x            f32 = 6.0
	plane_start_y            f32 = 163.0

	// Gun
	gun_rounds_per_min       f32 = 110.0
	bullet_speed             f32 = 116.0
	bullet_life              f32 = 1.15

	aim_lead                 f32 = 16.0

	bomb_gravity             f32 = 83.0
	explosion_life           f32 = 0.55
	plane_r                  f32 = 6.0

	// Dying
	twirl_life               f32 = 2.2

	twirl_fall_accel         f32 = 26.0
	twirl_fall_max           f32 = 78.0
	twirl_short              f32 = 0.45

	wreck_pause              f32 = 1.6
	boom_plane_dy            f32 = 6.0
	input_hold               f32 = 0.4
	respawn_delay            f32 = 1.1

	// Zeppelins
	zep_speed                f32 = 9.0
	zep_gun_interval         f32 = 2.3
	zep_spawn_min            f32 = 22.0
	zep_spawn_max            f32 = 75.0
	zep_range                f32 = 190.0

	zep_settle               f32 = 0.9
	zep_climb_accel          f32 = 11.0
	zep_fall_accel           f32 = 22.0
	zep_fall_drag            f32 = 1.4
	zep_fall_life            f32 = 3.2

	zep_flash_life           f32 = 0.4

	// Subs
	sub_speed                f32 = 6.0
	sub_gun_interval         f32 = 3.1
	sub_spawn_min            f32 = 11.0
	sub_spawn_max            f32 = 22.0

	// Flak / AA Gun / Base stuff
	flak_speed               f32 = 58.0
	flak_burst_time          f32 = 0.55
	flak_burst_radius        f32 = 11.0
	flak_burst_life          f32 = 0.7
	aa_gun_interval          f32 = 1.9
	aa_shell_speed           f32 = 46.0
	aa_range                 f32 = 210.0
	aa_gun_x                 f32 = 0.0
	aa_gun_y                 f32 = 0.0
	aa_respawn               f32 = 10.0
	base_respawn_min         f32 = 120.0
	base_respawn_max         f32 = 600.0

	shadow_y                 f32 = 169.0

	sky_top_r                f32 = 17.0
	sky_top_g                f32 = 68.0
	sky_top_b                f32 = 255.0
	sky_base_r               f32 = 136.0
	sky_base_g               f32 = 187.0
	sky_base_b               f32 = 255.0
	sky_bands                f32 = 7.0
	sky_band_h               f32 = 6.0

	water_cycle_hz           f32 = 6.0
	water_flows_left         f32 = 1.0

	sound_engine_hz          f32 = 12358.5
	sound_engine_loop_len    f32 = 745.0
	sound_engine_pitch_idle  f32 = 0.32
	sound_engine_pitch_step  f32 = 0.095
	sound_engine_pitch_max   f32 = 1.33
	sound_engine_rev_up      f32 = 0.3
	sound_engine_rev_down    f32 = 0.6
	sound_engine_pitch_speed f32 = 0.3
	sound_engine_pitch_glide f32 = 0.32
	sound_engine_gain        f32 = 0.5
	sound_sfx_gain           f32 = 0.55

	sound_hit_rate           f32 = 1.06
	sound_hit_gain           f32 = 0.9
	sound_crash_rate         f32 = 1.0
	sound_crash_gain         f32 = 0.9
	sound_boom_wreck_rate    f32 = 0.98
	sound_boom_wreck_gain    f32 = 1.0
	sound_boom_air_rate      f32 = 0.72
	sound_boom_air_gain      f32 = 1.0
	sound_boom_zep_rate      f32 = 0.65
	sound_boom_zep_gain      f32 = 0.9
	sound_boom_sub_rate      f32 = 0.85
	sound_boom_sub_gain      f32 = 0.85
	sound_boom_base_rate     f32 = 1.0
	sound_boom_base_gain     f32 = 0.8
	sound_boom_water_rate    f32 = 1.0
	sound_boom_water_gain    f32 = 0.9
	sound_boom_under_rate    f32 = 1.9
	sound_boom_under_gain    f32 = 0.7
	sound_boom_under_delay   f32 = 0.35
	sound_gun_rate           f32 = 1.0
	sound_gun_gain           f32 = 1.0
	sound_gun_gain_aa        f32 = 0.85
	sound_gun_gain_zep       f32 = 0.8
	sound_gun_gain_sub       f32 = 0.85
	sound_bomb_drop_rate     f32 = 0.5
	sound_bomb_drop_gain     f32 = 0.3
	sound_bomb_hit_rate      f32 = 1.35
	sound_bomb_hit_gain      f32 = 0.7

	// Screen / View
	join_distance            f32 = 236.0
	split_distance           f32 = 292.0
}

fn new_tune() &Tune {
	return &Tune{}
}

fn (t &Tune) free() {
	context.@allocator.free(&void(t))
}

fn tune_u8(v f32) u8 {
	if v <= 0.0 {
		return u8(0)
	}
	if v >= 255.0 {
		return u8(255)
	}
	return u8(v)
}

fn (t &Tune) gun_interval() f32 {
	if t.gun_rounds_per_min <= 0.0 {
		return 1.0
	}
	return 60.0 / t.gun_rounds_per_min
}

fn parse_f32(s string) ?f32 {
	v :: strconv.atof64(s, strconv.AtoF64Param{}) or { return none }
	return f32(v)
}

fn tune_path() string {
	return '${@code.root}/tune.txt'
}

fn (t &Tune) load(path string) int {
	text := os.read_file(path) or { return 0 }
	applied := 0
	n :: int(text.len)
	at := 0
	for at < n {
		end := at
		for end < n && text[end] != u8(10) {
			end = end + 1
		}
		line :: text.substr(at, end)
		at = end + 1

		kv :: make_tune_line(line)
		key :: kv.key
		val :: kv.val
		if key == '' {
			continue
		}
		number := parse_f32(val) or {
			eprintln('dogfight: ${path}: ${key} is not a number: "${val}"')
			continue
		}
		known := false
		$for f in $typeof(Tune).fields {
			if key == f.name {
				known = true
				t.$(f.name) = number
			}
		}
		if known {
			applied = applied + 1
		} else {
			eprintln('dogfight: ${path}: no such value "${key}"')
		}
	}
	return applied
}

struct TuneLine {
	key string
	val string
}

fn make_tune_line(line string) TuneLine {
	empty :: TuneLine{
		key: ''
		val: ''
	}
	n :: int(line.len)
	i := 0
	for i < n && (line[i] == u8(32) || line[i] == u8(9) || line[i] == u8(13)) {
		i = i + 1
	}
	if i >= n || line[i] == u8(35) {
		return empty
	}
	ks :: i
	for i < n && line[i] != u8(32) && line[i] != u8(9) && line[i] != u8(13) {
		i = i + 1
	}
	name :: line.substr(ks, i)
	for i < n && (line[i] == u8(32) || line[i] == u8(9)) {
		i = i + 1
	}
	vs :: i
	for i < n && line[i] != u8(32) && line[i] != u8(9) && line[i] != u8(13) {
		i = i + 1
	}
	return TuneLine{
		key: name
		val: line.substr(vs, i)
	}
}

fn (t &Tune) dump() string {
	sb := strings.new_builder(2048)
	sb.write_string('# Dogfight "fine" tuning (reload in game with F5)\n')
	sb.write_string('# Trying to get the feel of the original game...\n')
	$for f in $typeof(Tune).fields {
		sb.write_string('${f.name} '@comptime)
		sb.write_string(strconv.f32_str(t.$(f.name)))
		sb.write_string('\n')
	}
	return sb.clone()
}

fn (t &Tune) reload() {
	path :: tune_path()
	n :: t.load(path)
	if n == 0 {
		eprintln('dogfight: nothing read from ${path}')
		return
	}
	eprintln('dogfight: reloaded ${n} values from ${path}')
}
