// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math

// ChannelPosition is the speaker position of a channel.
pub enum ChannelPosition {
	none
	mono
	front_left
	front_right
	front_center
	lfe
	back_left
	back_right
	front_left_center
	front_right_center
	back_center
	side_left
	side_right
	top_center
	top_front_left
	top_front_center
	top_front_right
	top_back_left
	top_back_center
	top_back_right
	aux_0
	aux_1
	aux_2
	aux_3
	aux_4
	aux_5
	aux_6
	aux_7
	aux_8
	aux_9
	aux_10
	aux_11
	aux_12
	aux_13
	aux_14
	aux_15
	aux_16
	aux_17
	aux_18
	aux_19
	aux_20
	aux_21
	aux_22
	aux_23
	aux_24
	aux_25
	aux_26
	aux_27
	aux_28
	aux_29
	aux_30
	aux_31
}

// is_spatial returns `true` if `p` has a speaker direction.
pub fn (p ChannelPosition) is_spatial() bool {
	return p != .none && p != .mono && p != .lfe && int(p) < int(ChannelPosition.aux_0)
}

// direction returns the unit vector of speaker `p` with `x` to the right, `y` up and `-z` to the front.
pub fn (p ChannelPosition) direction() Vec3 {
	// azimuth in degrees with `0` front and positive right, and then elevation in degrees
	return match p {
		.front_left { vec3_from_angles(-45.0, 0.0) }
		.front_right { vec3_from_angles(45.0, 0.0) }
		.back_left { vec3_from_angles(-135.0, 0.0) }
		.back_right { vec3_from_angles(135.0, 0.0) }
		.front_left_center { vec3_from_angles(-22.5, 0.0) }
		.front_right_center { vec3_from_angles(22.5, 0.0) }
		.back_center { vec3_from_angles(180.0, 0.0) }
		.side_left { vec3_from_angles(-90.0, 0.0) }
		.side_right { vec3_from_angles(90.0, 0.0) }
		.top_center { vec3_from_angles(0.0, 90.0) }
		.top_front_left { vec3_from_angles(-45.0, 45.0) }
		.top_front_center { vec3_from_angles(0.0, 45.0) }
		.top_front_right { vec3_from_angles(45.0, 45.0) }
		.top_back_left { vec3_from_angles(-135.0, 45.0) }
		.top_back_center { vec3_from_angles(180.0, 45.0) }
		.top_back_right { vec3_from_angles(135.0, 45.0) }
		else { vec3_from_angles(0.0, 0.0) }
	}
}

// ChannelMap contains the positions of the channels for one frame.
pub struct ChannelMap {
	channels  int
	positions [c_max_channels]ChannelPosition
}

// default_channel_map returns the standard map of `channels` channels. Channels above 8 get `aux_*` positions.
pub fn default_channel_map(channels int) ChannelMap {
	m := ChannelMap{
		channels: channels
	}
	for i in 0..channels {
		if i >= c_max_channels {
			break
		}
		m.positions[i] = standard_position(channels, i)
	}
	return m
}

fn standard_position(channels int, i int) ChannelPosition {
	if channels == 1 {
		return .mono
	}
	if channels > 8 || i >= channels {
		return ChannelPosition(int(ChannelPosition.aux_0) + i % 32)
	}
	if i < 2 {
		return if i == 0 { .front_left } else { .front_right }
	}
	return match channels {
		3 {
			.front_center
		}
		4 {
			if i == 2 {
				.back_left
			} else {
				.back_right
			}
		}
		5 {
			match i {
				2 { .front_center }
				3 { .back_left }
				else { .back_right }
			}
		}
		6 {
			match i {
				2 { .front_center }
				3 { .lfe }
				4 { .back_left }
				else { .back_right }
			}
		}
		7 {
			match i {
				2 { .front_center }
				3 { .lfe }
				4 { .back_center }
				5 { .side_left }
				else { .side_right }
			}
		}
		else {
			match i {
				2 { .front_center }
				3 { .lfe }
				4 { .back_left }
				5 { .back_right }
				6 { .side_left }
				else { .side_right }
			}
		}
	}
}

// make_channel_map returns a map of `positions`.
pub fn make_channel_map(positions ...ChannelPosition) ChannelMap {
	m := ChannelMap{
		channels: positions.len
	}
	for i, p in positions {
		m.positions[i] = p
	}
	return m
}

// index_of returns the channel index of `p` in `m`, or `-1`.
pub fn (m &ChannelMap) index_of(p ChannelPosition) int {
	for i in 0..m.channels {
		if m.positions[i] == p {
			return i
		}
	}
	return -1
}

// is_equal returns `true` if `m` and `other` have the same positions.
pub fn (m &ChannelMap) is_equal(other &ChannelMap) bool {
	if m.channels != other.channels {
		return false
	}
	for i in 0..m.channels {
		if m.positions[i] != other.positions[i] {
			return false
		}
	}
	return true
}

// ChannelMixMode selects how `ChannelConverter` maps channels without a position in the other map.
pub enum ChannelMixMode {
	rectangular // spread by speaker direction
	simple // drops excess channels, silences missing ones and copies mono to all
	custom_weights // weights of `ChannelConverterConfig.weights`
}

// ChannelConverterConfig configures `make_channel_converter`.
@[params]
pub struct ChannelConverterConfig {
	map_in   ChannelMap
	map_out  ChannelMap
	mix_mode ChannelMixMode = .rectangular
	weights  [c_max_channels][c_max_channels]f32 // `[in][out]` gains of `.custom_weights`
}

enum ChannelConversionPath {
	passthrough
	shuffle
	mono_in
	mono_out
	weights
}

// ChannelConverter converts interleaved `f32` frames from one channel map to another.
pub struct ChannelConverter {
	channels_in  int
	channels_out int
	path         ChannelConversionPath
	shuffle      [c_max_channels]int // input index of each output or `-1` for silence
	weights      [c_max_channels][c_max_channels]f32
}

// make_channel_converter returns a converter of `cfg`.
pub fn make_channel_converter(cfg ChannelConverterConfig) !ChannelConverter {
	map_in :: cfg.map_in
	map_out :: cfg.map_out
	if map_in.channels < 1 || map_out.channels < 1 || map_in.channels > c_max_channels
		|| map_out.channels > c_max_channels {
		return error('audio: unsupported channel counts ${map_in.channels} -> ${map_out.channels}'@error)
	}
	cc := ChannelConverter{
		channels_in:  map_in.channels
		channels_out: map_out.channels
	}
	if cfg.mix_mode == .custom_weights {
		cc.path = .weights
		cc.weights = cfg.weights
		return cc
	}
	if map_in.is_equal(&map_out) {
		cc.path = .passthrough
		return cc
	}
	if map_in.channels == 1 && (map_in.positions[0] == .mono || cfg.mix_mode == .simple) {
		cc.path = .mono_in
		return cc
	}
	if map_out.channels == 1 && map_out.positions[0] == .mono {
		cc.path = .mono_out
		return cc
	}
	// same set of positions in another order is a shuffle like simple mode
	all_found := true
	for o in 0..map_out.channels {
		cc.shuffle[o] = map_in.index_of(map_out.positions[o])
		if cc.shuffle[o] < 0 {
			all_found = false
		}
	}
	if cfg.mix_mode == .simple {
		if !all_found {
			for o in 0..map_out.channels {
				if cc.shuffle[o] < 0 && o < map_in.channels && map_out.index_of(map_in.positions[o]) < 0 {
					cc.shuffle[o] = o
				}
			}
		}
		cc.path = .shuffle
		return cc
	}
	if all_found && map_in.channels == map_out.channels {
		cc.path = .shuffle
		return cc
	}
	cc.path = .weights
	for i in 0..map_in.channels {
		pos_in :: map_in.positions[i]
		same :: map_out.index_of(pos_in)
		if same >= 0 {
			cc.weights[i][same] = f32(1.0)
			continue
		}
		if pos_in == .lfe || !pos_in.is_spatial() {
			// drop LFE and aux channels with no output
			continue
		}
		// normalize and spread by angle to all output speakers
		dir_in :: pos_in.direction()
		power := f32(0.0)
		for o in 0..map_out.channels {
			pos_out :: map_out.positions[o]
			if pos_out == .mono {
				cc.weights[i][o] = f32(1.0)
				power += f32(1.0)
				continue
			}
			if !pos_out.is_spatial() {
				continue
			}
			d :: dir_in.dot(pos_out.direction())
			if d > f32(0.0) {
				cc.weights[i][o] = d
				power += d * d
			}
		}
		if power > f32(0.0) {
			scale :: f32(1.0) / math.sqrtf(power)
			for o in 0..map_out.channels {
				cc.weights[i][o] *= scale
			}
		}
	}
	return cc
}

// process processes `pcm_frames` frames at `src` to `dst` with the channel conversion.
// NOTE:`src` and `dst` must not overlap unless counts are equal!
pub fn (cc &ChannelConverter) process(dst &f32, src &f32, pcm_frames int) {
	cin :: cc.channels_in
	cout :: cc.channels_out
	match cc.path {
		.passthrough {
			copy_f32(dst, src, i64(pcm_frames * cin))
		}
		.mono_in {
			for f := pcm_frames - 1; f >= 0; f-- {
				v :: src[f]
				for o in 0..cout {
					dst[f * cout + o] = v
				}
			}
		}
		.mono_out {
			scale :: f32(1.0) / f32(cin)
			for f in 0..pcm_frames {
				sum := f32(0.0)
				for i in 0..cin {
					sum += src[f * cin + i]
				}
				dst[f] = sum * scale
			}
		}
		.shuffle {
			tmp := [c_max_channels]f32{}
			for f in 0..pcm_frames {
				for o in 0..cout {
					k :: cc.shuffle[o]
					tmp[o] = if k >= 0 { src[f * cin + k] } else { f32(0.0) }
				}
				for o in 0..cout {
					dst[f * cout + o] = tmp[o]
				}
			}
		}
		.weights {
			tmp := [c_max_channels]f32{}
			for f in 0..pcm_frames {
				for o in 0..cout {
					sum := f32(0.0)
					for i in 0..cin {
						sum += src[f * cin + i] * cc.weights[i][o]
					}
					tmp[o] = sum
				}
				for o in 0..cout {
					dst[f * cout + o] = tmp[o]
				}
			}
		}
	}
}
