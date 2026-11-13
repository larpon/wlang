// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math

// TODO: move/use VecX types via math.vec

pub struct Vec3 {
	x f32
	y f32
	z f32
}

pub fn vec3(x f32, y f32, z f32) Vec3 {
	return Vec3{
		x: x
		y: y
		z: z
	}
}

// vec3_from_angles returns unit vector of `azimuth` and `elevation` degrees.
// NOTE: `azimuth` of `0` is front and positive `azimuth` is right
pub fn vec3_from_angles(azimuth f64, elevation f64) Vec3 {
	az :: azimuth * c_pi / 180.0
	el :: elevation * c_pi / 180.0
	return Vec3{
		x: f32(math.sin(az) * math.cos(el))
		y: f32(math.sin(el))
		z: f32(-math.cos(az) * math.cos(el))
	}
}

// add returns `v` + `o`.
pub fn (v Vec3) add(o Vec3) Vec3 {
	return vec3(v.x + o.x, v.y + o.y, v.z + o.z)
}

// sub returns `v` - `o`.
pub fn (v Vec3) sub(o Vec3) Vec3 {
	return vec3(v.x - o.x, v.y - o.y, v.z - o.z)
}

// scale returns `v` times `s`.
pub fn (v Vec3) scale(s f32) Vec3 {
	return vec3(v.x * s, v.y * s, v.z * s)
}

// dot returns dot product of `v` and `o`.
pub fn (v Vec3) dot(o Vec3) f32 {
	return v.x * o.x + v.y * o.y + v.z * o.z
}

// cross returns cross product of `v` and `o`.
pub fn (v Vec3) cross(o Vec3) Vec3 {
	return vec3(v.y * o.z - v.z * o.y, v.z * o.x - v.x * o.z, v.x * o.y - v.y * o.x)
}

// length returns length of `v`.
pub fn (v Vec3) length() f32 {
	return math.sqrtf(v.dot(v))
}

// normalize returns `v` scaled to length `1`, or `v` if it has zero length.
pub fn (v Vec3) normalize() Vec3 {
	len :: v.length()
	if len == f32(0.0) {
		return v
	}
	return v.scale(f32(1.0) / len)
}

// AttenuationModel selects how gain of a sound falls with distance.
pub enum AttenuationModel {
	none
	inverse
	linear
	exponential
}

// Positioning selects if a sound position is in world space or relative to listener.
pub enum Positioning {
	absolute
	relative
}

// Cone is a direction cone of a sound or listener with angles in radians.
pub struct Cone {
	inner_angle f32 = f32(c_tau)
	outer_angle f32 = f32(c_tau)
	outer_gain  f32
}

// gain returns gain of `c` for angle cosine `cos_angle` between cone direction and a vector.
pub fn (c &Cone) gain(cos_angle f32) f32 {
	if c.inner_angle >= f32(c_tau) {
		return f32(1.0)
	}
	cos_inner :: math.cosf(c.inner_angle * f32(0.5))
	cos_outer :: math.cosf(c.outer_angle * f32(0.5))
	if cos_angle > cos_inner {
		return f32(1.0)
	}
	if cos_angle < cos_outer {
		return c.outer_gain
	}
	t :: (cos_angle - cos_outer) / (cos_inner - cos_outer)
	return c.outer_gain + (f32(1.0) - c.outer_gain) * t
}

// Listener is position and orientation of an ear in 3D space.
pub struct Listener {
	position       Vec3
	direction      Vec3 = Vec3{
		z: -1.0
	}
	velocity       Vec3
	world_up       Vec3 = Vec3{
		y: 1.0
	}
	cone           Cone
	speed_of_sound f32 = f32(343.3)
	enabled        bool = true
}

// to_listener_space returns `p` relative to listener `l` with `x` right, `y` up and `-z` front.
pub fn (l &Listener) to_listener_space(p Vec3) Vec3 {
	forward :: l.direction.normalize()
	right :: forward.cross(l.world_up).normalize()
	up :: right.cross(forward)
	d :: p.sub(l.position)
	return vec3(d.dot(right), d.dot(up), -d.dot(forward))
}

// direction_to_listener_space returns direction `d` relative to orientation of listener `l`.
pub fn (l &Listener) direction_to_listener_space(d Vec3) Vec3 {
	forward :: l.direction.normalize()
	right :: forward.cross(l.world_up).normalize()
	up :: right.cross(forward)
	return vec3(d.dot(right), d.dot(up), -d.dot(forward))
}

@[params]
pub struct SpatializerConfig {
	channels_in                    int = 1
	channels_out                   int = 2
	channel_map_out                ChannelMap
	attenuation_model              AttenuationModel = .inverse
	positioning                    Positioning = .absolute
	min_gain                       f32
	max_gain                       f32 = f32(1.0)
	min_distance                   f32 = f32(1.0)
	max_distance                   f32 = f32(3.4e38)
	rolloff                        f32 = f32(1.0)
	cone                           Cone
	doppler_factor                 f32 = f32(1.0)
	directional_attenuation_factor f32 = f32(1.0)
	min_spatialization_gain        f32 = f32(0.2) // gain of speakers facing away from sound
}

pub struct Spatializer {
	config        SpatializerConfig
	converter     ChannelConverter
	position      Vec3
	direction     Vec3 = Vec3{
		z: -1.0
	}
	velocity      Vec3
	doppler_pitch f32 = f32(1.0)
	gains         [c_max_channels]f32 // gains of last processed frame (start of ramp to changed gains)
	has_gains     bool
}

// make_spatializer returns a `Spatializer`.
pub fn make_spatializer(cfg SpatializerConfig) !Spatializer {
	map_out := cfg.channel_map_out
	if map_out.channels == 0 {
		map_out = default_channel_map(cfg.channels_out)
	}
	map_in :: default_channel_map(cfg.channels_in)
	return Spatializer{
		config:    SpatializerConfig{
			...cfg
			channel_map_out: map_out
		}
		converter: make_channel_converter(map_in: map_in, map_out: map_out)!
	}
}

// attenuation returns distance gain of `s` at `distance`.
pub fn (s &Spatializer) attenuation(distance f32) f32 {
	if s.config.min_distance >= s.config.max_distance {
		return f32(1.0)
	}
	d :: clampf(distance, s.config.min_distance, s.config.max_distance)
	return match s.config.attenuation_model {
		.none {
			f32(1.0)
		}
		.inverse {
			s.config.min_distance / (s.config.min_distance + s.config.rolloff * (d - s.config.min_distance))
		}
		.linear {
			f32(1.0) - s.config.rolloff * (d - s.config.min_distance) / (s.config.max_distance - s.config.min_distance)
		}
		.exponential {
			math.powf(d / s.config.min_distance, -s.config.rolloff)
		}
	}
}

// process processes `pcm_frames` frames of `channels_in` at `src` into `channels_out` at `dst`.
// It pans, attenuates and converts frames and updates `doppler_pitch`.
// NOTE: `listener` can be `nil` for no spatialization
pub fn (s &Spatializer) process(listener &Listener, dst &f32, src &f32, pcm_frames int) {
	cout :: s.config.channels_out
	s.converter.process(dst, src, pcm_frames)
	target := [c_max_channels]f32{}
	for o in 0..cout {
		target[o] = f32(1.0)
	}
	if listener != nil && listener.enabled && s.config.attenuation_model != .none {
		rel := s.position
		rel_dir := s.direction
		if s.config.positioning == .absolute {
			rel = listener.to_listener_space(s.position)
			rel_dir = listener.direction_to_listener_space(s.direction)
		}
		distance :: rel.length()
		gain := s.attenuation(distance)
		to_listener :: if distance > f32(0.0) { rel.scale(f32(-1.0) / distance) } else { vec3(0.0, 0.0, 1.0) }
		// sound cone faces listener and listener cone faces sound
		gain *= s.config.cone.gain(rel_dir.normalize().dot(to_listener))
		if distance > f32(0.0) {
			gain *= listener.cone.gain(-rel.z / distance)
		}
		gain = clampf(gain, s.config.min_gain, s.config.max_gain)
		// pan sounds less the closer they are inside `min_distance`
		spatial := s.config.directional_attenuation_factor
		if distance < s.config.min_distance && s.config.min_distance > f32(0.0) {
			spatial *= distance / s.config.min_distance
		}
		unit :: if distance > f32(0.0) { rel.scale(f32(1.0) / distance) } else { vec3(0.0, 0.0, -1.0) }
		for o in 0..cout {
			pos :: s.config.channel_map_out.positions[o]
			channel_gain := f32(1.0)
			if pos.is_spatial() {
				d :: (unit.dot(pos.direction()) + f32(1.0)) * f32(0.5)
				panned :: s.config.min_spatialization_gain + (f32(1.0) - s.config.min_spatialization_gain) * d
				channel_gain = f32(1.0) + (panned - f32(1.0)) * spatial
			}
			target[o] = gain * channel_gain
		}
		world_rel :: if s.config.positioning == .absolute { s.position.sub(listener.position) } else { s.position }
		speed :: listener.speed_of_sound
		s.doppler_pitch = doppler_pitch(world_rel, s.velocity, listener.velocity, speed, s.config.doppler_factor)
	} else {
		s.doppler_pitch = f32(1.0)
	}
	if !s.has_gains {
		s.gains = target
		s.has_gains = true
	}
	// ramp from last gains to avoid zipper noise
	inv :: if pcm_frames > 0 { f32(1.0) / f32(pcm_frames) } else { f32(0.0) }
	for o in 0..cout {
		from :: s.gains[o]
		step :: (target[o] - from) * inv
		for f in 0..pcm_frames {
			dst[f * cout + o] *= from + step * f32(f + 1)
		}
		s.gains[o] = target[o]
	}
}

// doppler_pitch returns pitch factor of a sound at position `rel` relative to listener.
// Sound moves at `sound_velocity` and the listener moves at `listener_velocity`.
pub fn doppler_pitch(rel Vec3, sound_velocity Vec3, listener_velocity Vec3, speed_of_sound f32, factor f32) f32 {
	len :: rel.length()
	if len == f32(0.0) || factor == f32(0.0) {
		return f32(1.0)
	}
	dir :: rel.scale(f32(1.0) / len)
	vls :: listener_velocity.dot(dir) * factor
	vss :: sound_velocity.dot(dir) * factor
	return clampf((speed_of_sound + vls) / (speed_of_sound + vss), f32(0.1), f32(10.0))
}
