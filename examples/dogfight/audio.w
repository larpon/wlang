// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import sdl

audio_rate :: 44100
audio_channels :: 2

audio_frames :: 1024
audio_bytes :: audio_frames * audio_channels * 2

audio_queue_target :: audio_bytes * 3

audio_step :: f32(sample_rate) / f32(audio_rate)

max_sfx :: 8

struct Sfx {
	active   bool
	bank_at  int // sound start pos in sample bank
	len      int
	bank_pos f32 // (sample) position in bank
	rate     f32 // samples per output frame
	gain     f32
	pan      f32 // -1 fully left, +1 fully right
	delay    f32
	probe    bool
}

struct EngineVoice {
	pos   f32
	pitch f32
	on    bool
}

struct SideEcho {
	alive    bool
	wreck    bool
	sunk     bool
	burst    bool
	hangar   bool
	aa_alive bool
	bombs    int
	gun      u32
	aa       u32
}

struct ZepEcho {
	shots u32
	hit   bool
}

struct SubEcho {
	shots u32
	alive bool
}

struct Audio {
	assets   &Assets
	tune     &Tune
	stream   &sdl.AudioStream
	buf      []u8
	sfx      []Sfx
	engines  []EngineVoice
	sides    []SideEcho
	zeps     []ZepEcho
	subs     []SubEcho
	bombs    []bool
	audition Audition
	muted    bool
	ok       bool
	peak     int
}

fn make_audio(assets &Assets, tune &Tune) Audio {
	a := Audio{
		assets:   assets
		tune:     tune
		stream:   nil
		buf:      []u8{}
		sfx:      []Sfx{}
		engines:  []EngineVoice{}
		sides:    []SideEcho{}
		zeps:     []ZepEcho{}
		subs:     []SubEcho{}
		bombs:    []bool{}
		audition: Audition{
			at:      0
			walk_at: 0
			cur_at:  0
			cur_len: 0
			repeat:  true
			rate:    1.0
		}
		muted:    false
		ok:       false
		peak:     0
	}
	for i := 0; i < max_sfx; i++ {
		a.sfx << Sfx{}
	}
	for i := 0; i < 2; i++ {
		a.engines << EngineVoice{
			pos:   0.0
			pitch: tune.sound_engine_pitch_idle
			on:    false
		}
		a.sides << SideEcho{
			alive:    true
			wreck:    false
			sunk:     false
			burst:    false
			hangar:   true
			aa_alive: true
			bombs:    0
			gun:      u32(0)
			aa:       u32(0)
		}
	}
	for i := 0; i < max_bombs; i++ {
		a.bombs << false
	}
	for i := 0; i < max_zeppelins; i++ {
		a.zeps << ZepEcho{
			shots: u32(0)
			hit:   false
		}
	}
	for i := 0; i < max_subs; i++ {
		a.subs << SubEcho{
			shots: u32(0)
			alive: false
		}
	}
	return a
}

fn (a &Audio) open() bool {
	spec := sdl.AudioSpec{
		format:   .s16le
		channels: audio_channels
		freq:     audio_rate
	}
	device :: sdl.open_audio_device_stream(sdl.audio_device_default_playback, &spec, nil, nil)
	if device == nil {
		eprintln('dogfight: no audio device, playing without sound')
		return false
	}
	if a.assets.samples.len < sample_boom_at + sample_boom_len {
		eprintln('dogfight: the original samples were not packaged, playing without sound')
		sdl.destroy_audio_stream(device)
		return false
	}
	sdl.resume_audio_stream_device(device)
	a.stream = device
	a.buf = []u8{len: audio_bytes}
	a.ok = true
	return true
}

fn (a &Audio) close() {
	$if @d.audio_probe {
		loudest :: a.peak
		println('audio: peak mixed sample ${loudest} of 18000')
	}
	if a.stream != nil {
		sdl.destroy_audio_stream(a.stream)
		a.stream = nil
	}
	if a.buf.len > 0 {
		a.buf.free()
	}
	a.sfx.free()
	a.engines.free()
	a.sides.free()
	a.zeps.free()
	a.subs.free()
	a.bombs.free()
	a.ok = false
}

fn put_s16(p &u8, off int, v int) {
	x := v
	if x < -32768 {
		x = -32768
	}
	if x > 32767 {
		x = 32767
	}
	if x < 0 {
		x = x + 65536
	}
	binary.write_le_u16_ptr(p, off, u16(x))
}

// engine_step returns how far the engine loop moves per frame at pitch `pitch`.
fn (t &Tune) engine_step(pitch f32) f32 {
	if t.sound_engine_hz <= 0.0 {
		return audio_step
	}
	return t.sound_engine_hz * pitch / f32(audio_rate)
}

fn (t &Tune) engine_top_step() int {
	if t.sound_engine_pitch_step <= 0.0 {
		return 0
	}
	n :: int((t.sound_engine_pitch_max - t.sound_engine_pitch_idle - t.sound_engine_pitch_speed) / t.sound_engine_pitch_step)
	if n < 0 {
		return 0
	}
	return n
}

fn (t &Tune) engine_pitch_for(step int, speed f32, max_speed f32) f32 {
	ladder :: t.sound_engine_pitch_idle + f32(step) * t.sound_engine_pitch_step
	air :: t.sound_engine_pitch_speed * fclamp(speed / max_speed, 0.0, 1.0)
	return fclamp(ladder + air, t.sound_engine_pitch_idle, t.sound_engine_pitch_max)
}

fn (a &Audio) engine_voices(w &World, world_voices bool) {
	dt :: f32(audio_frames) / f32(audio_rate)
	for s := 0; s < 2; s++ {
		p :: w.planes[s]
		e := a.engines[s]
		e.on = p.alive && p.engine_on && world_voices
		if !e.on {
			e.pitch = a.tune.sound_engine_pitch_idle
			a.engines[s] = e
			continue
		}
		target :: a.tune.engine_pitch_for(p.rev, p.speed, a.tune.max_speed)
		glide :: a.tune.sound_engine_pitch_glide
		if glide <= 0.0 {
			e.pitch = target
			a.engines[s] = e
			continue
		}
		most :: glide * dt
		d := target - e.pitch
		if d > most {
			d = most
		}
		if d < -most {
			d = -most
		}
		e.pitch = e.pitch + d
		a.engines[s] = e
	}
}

// play plays a game sound.
fn (a &Audio) play(at int, length int, side Side, gain f32, rate f32) {
	if a.muted {
		return
	}
	a.play_tagged(at, length, side, gain, rate, 0.0, false)
}

// play_delayed does the same as `play` but with a `delay` in seconds.
fn (a &Audio) play_delayed(at int, length int, side Side, gain f32, rate f32, delay f32) {
	if a.muted {
		return
	}
	a.play_tagged(at, length, side, gain, rate, delay, false)
}

fn (a &Audio) play_tagged(at int, length int, side Side, gain f32, rate f32, delay f32, probe bool) {
	if !a.ok {
		return
	}
	pan := f32(-0.75)
	if side == .de {
		pan = 0.75
	}
	for i := 0; i < a.sfx.len; i++ {
		if !a.sfx[i].active {
			a.sfx[i] = Sfx{
				active:   true
				bank_at:  at
				len:      length
				bank_pos: 0.0
				rate:     rate
				gain:     gain
				pan:      pan
				delay:    delay
				probe:    probe
			}
			return
		}
	}
}

fn (a &Audio) play_world_sound(w &World) {
	for s := 0; s < 2; s++ {
		p :: w.planes[s]
		e := a.sides[s]

		if e.alive && !p.alive {
			a.play(sample_smash_at, sample_smash_len, Side(s), a.tune.sound_hit_gain, audio_step * a.tune.sound_hit_rate)
		}
		e.alive = p.alive

		wrecked :: p.wreck > 0.0
		if wrecked && !e.wreck {
			a.play(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_crash_gain, audio_step * a.tune.sound_crash_rate)
		}
		if e.wreck && !wrecked {
			a.play(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_boom_wreck_gain, audio_step * a.tune.sound_boom_wreck_rate)
		}
		e.wreck = wrecked

		burst :: p.air_burst && !p.alive && p.dying <= 0.0
		if burst && !e.burst {
			a.play(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_boom_air_gain, audio_step * a.tune.sound_boom_air_rate)
		}
		e.burst = burst

		sunk :: !p.alive && p.dying <= 0.0 && is_water(p.x)
		if sunk && !e.sunk {
			a.play(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_boom_water_gain, audio_step * a.tune.sound_boom_water_rate)
			a.play_delayed(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_boom_under_gain, audio_step * a.tune.sound_boom_under_rate, a.tune.sound_boom_under_delay)
		}
		e.sunk = sunk

		if p.bombs < e.bombs {
			a.play(sample_gun_at, sample_gun_len, Side(s), a.tune.sound_bomb_drop_gain, audio_step * a.tune.sound_bomb_drop_rate)
		}
		e.bombs = p.bombs

		if e.hangar && !w.hangars[s].alive {
			a.play(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_boom_base_gain, audio_step * a.tune.sound_boom_base_rate)
		}
		e.hangar = w.hangars[s].alive

		if e.aa_alive && !w.guns[s].alive {
			a.play(sample_boom_at, sample_boom_len, Side(s), a.tune.sound_boom_base_gain, audio_step * a.tune.sound_boom_base_rate)
		}
		e.aa_alive = w.guns[s].alive
		a.sides[s] = e
	}

	for i := 0; i < w.zeppelins.len && i < a.zeps.len; i++ {
		hit :: w.zeppelins[i].dying > 0.0
		if hit && !a.zeps[i].hit {
			a.play(sample_boom_at, sample_boom_len, w.zeppelins[i].side, a.tune.sound_boom_zep_gain, audio_step * a.tune.sound_boom_zep_rate)
		}
		a.zeps[i].hit = hit
	}
	for i := 0; i < w.subs.len && i < a.subs.len; i++ {
		alive :: w.subs[i].active
		if a.subs[i].alive && !alive {
			a.play(sample_boom_at, sample_boom_len, w.subs[i].side, a.tune.sound_boom_sub_gain, audio_step * a.tune.sound_boom_sub_rate)
		}
		a.subs[i].alive = alive
	}
	for i := 0; i < w.bombs.len && i < a.bombs.len; i++ {
		live :: w.bombs[i].active
		if a.bombs[i] && !live {
			a.play(sample_boom_at, sample_boom_len, w.bombs[i].owner, a.tune.sound_bomb_hit_gain, audio_step * a.tune.sound_bomb_hit_rate)
		}
		a.bombs[i] = live
	}
}

// update_world_sound updates (and mix) one sound buffer.
fn (a &Audio) update_world_sound(w &World, local_side Side, both bool, world_voices bool) {
	if !a.ok {
		return
	}
	if world_voices && !a.muted {
		a.play_world_sound(w)
	}

	if sdl.get_audio_stream_queued(a.stream) > audio_queue_target {
		return
	}

	out :: &u8(a.buf.data)

	if w.paused {
		for i := 0; i < audio_frames; i++ {
			put_s16(out, i * 4, 0)
			put_s16(out, i * 4 + 2, 0)
		}
		sdl.put_audio_stream_data(a.stream, a.buf.data, audio_bytes)
		return
	}

	if world_voices {
		for s := 0; s < 2; s++ {
			side :: Side(s)
			p :: w.planes[s]
			if p.alive && p.shots > a.sides[s].gun {
				a.play(sample_gun_at, sample_gun_len, side, a.tune.sound_gun_gain, audio_step * a.tune.sound_gun_rate)
			}
			a.sides[s].gun = p.shots

			g :: w.guns[s]
			if g.alive && g.shots > a.sides[s].aa {
				a.play(sample_gun_at, sample_gun_len, side, a.tune.sound_gun_gain_aa, audio_step * a.tune.sound_gun_rate)
			}
			a.sides[s].aa = g.shots
		}
		for i := 0; i < w.zeppelins.len && i < a.zeps.len; i++ {
			z :: w.zeppelins[i]
			if z.active && z.shots > a.zeps[i].shots {
				a.play(sample_gun_at, sample_gun_len, z.side, a.tune.sound_gun_gain_zep, audio_step * a.tune.sound_gun_rate)
			}
			a.zeps[i].shots = z.shots
		}
		for i := 0; i < w.subs.len && i < a.subs.len; i++ {
			sb :: w.subs[i]
			if sb.active && sb.shots > a.subs[i].shots {
				a.play(sample_gun_at, sample_gun_len, sb.side, a.tune.sound_gun_gain_sub, audio_step * a.tune.sound_gun_rate)
			}
			a.subs[i].shots = sb.shots
		}
	}

	buf_dt :: f32(audio_frames) / f32(audio_rate)
	for k := 0; k < a.sfx.len; k++ {
		if a.sfx[k].active && a.sfx[k].delay > 0.0 {
			a.sfx[k].delay = a.sfx[k].delay - buf_dt
		}
	}

	a.engine_voices(w, world_voices)

	for i := 0; i < audio_frames; i++ {
		left := f32(0.0)
		right := f32(0.0)

		for s := 0; s < 2; s++ {
			side :: Side(s)
			if !a.engines[s].on || a.muted {
				continue
			}
			loop := a.tune.sound_engine_loop_len
			if loop < 8.0 || loop > f32(sample_engine_len - sample_engine_loop_at) {
				loop = f32(sample_engine_loop_len)
			}
			pos := a.engines[s].pos + a.tune.engine_step(a.engines[s].pitch)
			for pos >= loop {
				pos = pos - loop
			}
			a.engines[s].pos = pos

			amp := a.tune.sound_engine_gain
			if !both && side != local_side {
				amp = amp * 0.45
			}
			v :: a.assets.engine_sample(pos) * amp
			// Player GB = left speaker
			// Player DE = right speaker
			if side == .gb {
				left = left + v * 0.85
				right = right + v * 0.28
			} else {
				left = left + v * 0.28
				right = right + v * 0.85
			}
		}

		for k := 0; k < a.sfx.len; k++ {
			e := a.sfx[k]
			if !e.active || e.delay > 0.0 {
				continue
			}
			pos := e.bank_pos + e.rate
			if int(pos) >= e.len {
				e.active = false
				a.sfx[k] = e
				continue
			}
			e.bank_pos = pos
			a.sfx[k] = e
			v :: a.assets.sample_at(e.bank_at, pos) * e.gain * a.tune.sound_sfx_gain
			lg :: (1.0 - e.pan) * 0.5
			rg :: (1.0 + e.pan) * 0.5
			left = left + v * lg
			right = right + v * rg
		}

		frame_at :: i * 4
		lv :: int(fclamp(left, -1.0, 1.0) * 18000.0)
		rv :: int(fclamp(right, -1.0, 1.0) * 18000.0)
		put_s16(out, frame_at, lv)
		put_s16(out, frame_at + 2, rv)
		$if @d.audio_probe {
			if iabs(lv) > a.peak {
				a.peak = iabs(lv)
			}
			if iabs(rv) > a.peak {
				a.peak = iabs(rv)
			}
		}
	}

	sdl.put_audio_stream_data(a.stream, a.buf.data, audio_bytes)
}

fn (a &Audio) toggle_mute() {
	a.muted = !a.muted
	if a.muted {
		println('audio: game sound muted')
	} else {
		println('audio: game sound on')
	}
}

// TODO: hide the actual code for all this fiddle-machinery behind a `-d` flag...

// Audition is state intended for tweaking sounds via `-d audition`
struct Audition {
	at      int
	walk_at int

	cur_at  int
	cur_len int

	repeat  bool = true

	rate    f32 = 1.0
}

audition_walk_step :: 1024

struct Sound {
	name string
	at   int
	len  int
}

fn audition_sounds() []Sound {
	out := []Sound{}
	out << Sound{
		name: 'engine, base'
		at:   sample_engine_at
		len:  sample_engine_clean
	}
	out << Sound{
		name: 'engine, loop'
		at:   sample_engine_loop_at
		len:  sample_engine_loop_len
	}
	out << Sound{
		name: 'WEIRD (CORRUPT?) AUDIO'
		at:   sample_engine_clean
		len:  506
	}
	out << Sound{
		name: 'engine, tail'
		at:   8100
		len:  sample_engine_len - 8100
	}
	out << Sound{
		name: 'gun, single shot'
		at:   sample_gun_at
		len:  sample_gun_len
	}
	out << Sound{
		name: 'explosion'
		at:   sample_boom_at
		len:  sample_boom_len
	}
	out << Sound{
		name: 'smash'
		at:   sample_smash_at
		len:  sample_smash_len
	}
	return out
}

fn (a &Audio) audition_nudge_rate(faster bool) {
	if faster {
		a.audition.rate = a.audition.rate * 1.25
	} else {
		a.audition.rate = a.audition.rate * 0.8
	}
	a.audition.rate = fclamp(a.audition.rate, 0.25, 8.0)
	rate :: a.audition.rate
	effective :: f32(sample_rate) * rate
	loop :: f32(sample_engine_loop_len)
	println('audition: rate x${rate} = ${effective} Hz, engine fundamental ${effective / loop} Hz')
}

fn (a &Audio) audition_list() {
	all := audition_sounds()
	println('audition: ${all.len} named regions of ${a.assets.samples.len} samples.')
	println('  F6 next region, F11 plays it again, F10 repeat on/off, F7 walks the bank.')
	println('  F8/F9 slower/faster, M mutes the game. Repeat is on, so a region loops until changed.')
	println('  the bank records no rate - F8/F9 is how the right one gets found:')
	for i := 0; i < all.len; i++ {
		e :: all[i]
		end :: e.at + e.len - 1
		secs :: f32(e.len) / f32(sample_rate)
		println('  ${i}: ${e.at}..${end}  ${e.len} samples  ${secs}s  ${e.name}')
	}
	all.free()
}

fn (a &Audio) audition_named() {
	all := audition_sounds()
	if a.audition.at >= all.len {
		a.audition.at = 0
	}
	e :: all[a.audition.at]
	end :: e.at + e.len - 1
	at :: a.audition.at
	println('audition: [${at}] ${e.at}..${end} (${e.len}) ${e.name}')
	a.audition.at = at + 1
	a.audition_start(e.at, e.len)
	all.free()
}

fn (a &Audio) audition_walk() {
	total :: a.assets.samples.len
	if a.audition.walk_at >= total {
		a.audition.walk_at = 0
	}
	at :: a.audition.walk_at
	length := audition_walk_step
	if at + length > total {
		length = total - at
	}
	a.audition.walk_at = at + audition_walk_step
	println('audition: bank ${at}..${at + length - 1} of ${total}')
	a.audition_start(at, length)
}

fn (a &Audio) audition_start(at int, length int) {
	a.audition.cur_at = at
	a.audition.cur_len = length
	a.play_tagged(at, length, .gb, 1.0, audio_step * a.audition.rate, 0.0, true)
}

fn (a &Audio) audition_playing() bool {
	for i := 0; i < a.sfx.len; i++ {
		if a.sfx[i].active && a.sfx[i].probe {
			return true
		}
	}
	return false
}

fn (a &Audio) audition_keep_going() {
	if !a.audition.repeat || a.audition.cur_len <= 0 {
		return
	}
	if a.audition_playing() {
		return
	}
	a.play_tagged(a.audition.cur_at, a.audition.cur_len, .gb, 1.0, audio_step * a.audition.rate, 0.0, true)
}

fn (a &Audio) audition_again() {
	if a.audition.cur_len <= 0 {
		println('audition: nothing chosen yet - F6 picks a region')
		return
	}
	for i := 0; i < a.sfx.len; i++ {
		if a.sfx[i].probe {
			a.sfx[i].active = false
		}
	}
	at :: a.audition.cur_at
	end :: at + a.audition.cur_len - 1
	println('audition: again, ${at}..${end}')
	a.play_tagged(at, a.audition.cur_len, .gb, 1.0, audio_step * a.audition.rate, 0.0, true)
}

fn (a &Audio) audition_toggle_repeat() {
	a.audition.repeat = !a.audition.repeat
	if a.audition.repeat {
		println('audition: repeat on')
	} else {
		println('audition: repeat off')
	}
}
