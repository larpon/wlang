// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import math

pub struct Gainer {
	channels          int
	smooth_pcm_frames int = 256
	gains             [c_max_channels]f32
	old_gains         [c_max_channels]f32
	ramp_pos          int // frames into the ramp from `old_gains` to `gains`
	master            f32 = f32(1.0)
}

// make_gainer returns a gainer of `channels`.
pub fn make_gainer(channels int, smooth_pcm_frames int) Gainer {
	g := Gainer{
		channels:          channels
		smooth_pcm_frames: smooth_pcm_frames
		ramp_pos:          smooth_pcm_frames
	}
	for ch in 0..c_max_channels {
		g.gains[ch] = f32(1.0)
		g.old_gains[ch] = f32(1.0)
	}
	return g
}

fn (g &Gainer) current_gain(ch int) f32 {
	if g.ramp_pos >= g.smooth_pcm_frames || g.smooth_pcm_frames == 0 {
		return g.gains[ch]
	}
	t :: f32(g.ramp_pos) / f32(g.smooth_pcm_frames)
	return g.old_gains[ch] + (g.gains[ch] - g.old_gains[ch]) * t
}

// set_gain sets gain of all channels of `g` to `gain` using ramp.
pub fn (g &Gainer) set_gain(gain f32) {
	for ch in 0..g.channels {
		g.old_gains[ch] = g.current_gain(ch)
	}
	for ch in 0..g.channels {
		g.gains[ch] = gain
	}
	g.ramp_pos = 0
}

// set_gain_channels sets gain of each channel of `g` to `gains[ch]` using ramp.
pub fn (g &Gainer) set_gain_channels(gains []f32) {
	for ch in 0..g.channels {
		g.old_gains[ch] = g.current_gain(ch)
	}
	for ch in 0..g.channels {
		if ch < gains.len {
			g.gains[ch] = gains[ch]
		}
	}
	g.ramp_pos = 0
}

// set_master_volume sets gain on top of the channel gains without a ramp.
pub fn (g &Gainer) set_master_volume(volume f32) {
	g.master = volume
}

// process processes `pcm_frames` frames from `src` to `dst` with the gains.
// NOTE: `src` and `dst` can be the same buffer
pub fn (g &Gainer) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: g.channels
	f := 0
	for f < pcm_frames && g.ramp_pos < g.smooth_pcm_frames {
		g.ramp_pos++
		for ch in 0..ch_count {
			dst[f * ch_count + ch] = src[f * ch_count + ch] * g.current_gain(ch) * g.master
		}
		f++
	}
	for f < pcm_frames {
		for ch in 0..ch_count {
			dst[f * ch_count + ch] = src[f * ch_count + ch] * g.gains[ch] * g.master
		}
		f++
	}
}

pub enum PanMode {
	balance // attenuate the opposite side
	pan // move the opposite side over
}

// Panner pans stereo frames with `pan` from -1.0 for left to 1.0 for right
pub struct Panner {
	channels int = 2
	mode     PanMode = .balance
	pan      f32
}

// process processes `pcm_frames` frames from `src` to `dst` with the panning.
// NOTE: `src` and `dst` may be the same buffer
pub fn (p &Panner) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: p.channels
	if ch_count != 2 || p.pan == f32(0.0) {
		if dst != src {
			copy_f32(dst, src, i64(pcm_frames * ch_count))
		}
		return
	}
	pan :: clampf(p.pan, f32(-1.0), f32(1.0))
	if p.mode == .balance {
		left :: if pan > f32(0.0) { f32(1.0) - pan } else { f32(1.0) }
		right :: if pan < f32(0.0) { f32(1.0) + pan } else { f32(1.0) }
		for f in 0..pcm_frames {
			dst[f * 2] = src[f * 2] * left
			dst[f * 2 + 1] = src[f * 2 + 1] * right
		}
		return
	}
	for f in 0..pcm_frames {
		l :: src[f * 2]
		r :: src[f * 2 + 1]
		if pan > f32(0.0) {
			dst[f * 2] = l * (f32(1.0) - pan)
			dst[f * 2 + 1] = r + l * pan
		} else {
			dst[f * 2] = l + r * -pan
			dst[f * 2 + 1] = r * (f32(1.0) + pan)
		}
	}
}

// pan_gains returns the constant power left and right gain of a mono signal at `pan` in -1.0..1.0.
pub fn pan_gains(pan f32) [2]f32 {
	angle :: (clampf(pan, f32(-1.0), f32(1.0)) + f32(1.0)) * f32(c_pi / 4.0)
	return [2]f32{math.cosf(angle), math.sinf(angle)}
}

// Fader for fading volume linearly from `volume_begin` to `volume_end` over `length` frames.
pub struct Fader {
	channels     int
	volume_begin f32 = f32(1.0)
	volume_end   f32 = f32(1.0)
	length       i64
	cursor       i64
}

// set_fade sets and starts a fade from `volume_begin` to `volume_end` over `length` frames.
// NOTE: negative `volume_begin` starts from *current* volume
pub fn (fd &Fader) set_fade(volume_begin f32, volume_end f32, length i64) {
	begin :: if volume_begin < f32(0.0) { fd.current_volume() } else { volume_begin }
	fd.volume_begin = begin
	fd.volume_end = volume_end
	fd.length = if length < 0 { i64(0) } else { length }
	fd.cursor = 0
}

// current_volume returns the current `fd` volume.
pub fn (fd &Fader) current_volume() f32 {
	if fd.cursor >= fd.length {
		return fd.volume_end
	}
	t :: f32(f64(fd.cursor) / f64(fd.length))
	return fd.volume_begin + (fd.volume_end - fd.volume_begin) * t
}

// is_fading returns `false` if `fd` has reached `volume_end`, `true` otherwise.
pub fn (fd &Fader) is_fading() bool {
	return fd.cursor < fd.length
}

// process processes `pcm_frames` frames from `src` to `dst` with the fade. `src` and `dst` may be the same buffer.
pub fn (fd &Fader) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: fd.channels
	if fd.cursor >= fd.length {
		v :: fd.volume_end
		for i in 0..pcm_frames * ch_count {
			dst[i] = src[i] * v
		}
		return
	}
	for f in 0..pcm_frames {
		v :: fd.current_volume()
		for ch in 0..ch_count {
			dst[f * ch_count + ch] = src[f * ch_count + ch] * v
		}
		if fd.cursor < fd.length {
			fd.cursor++
		}
	}
}

@[params]
pub struct DelayConfig {
	channels             int = 2
	sample_rate          int = c_default_sample_rate
	delay_pcm_frames     int = 24000
	max_delay_pcm_frames int // `0` for `delay_pcm_frames` or larger for delay time automation
	decay                f32 = f32(0.5) // feedback in 0.0..1.0
	wet                  f32 = f32(1.0)
	dry                  f32 = f32(1.0)
	delay_start          bool // input is delayed too instead of only the feedback
	ping_pong            bool // stereo feedback alternates between left and right
	allocator            mem.Allocator
}

pub struct Delay {
	config DelayConfig
	buffer []f32
	length int // frames of `buffer`
	cursor int
}

// new_delay returns a heap allocated delay of `cfg`.
pub fn new_delay(cfg DelayConfig) !&Delay {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.delay_pcm_frames < 1 {
		return error('audio: unsupported delay of ${cfg.delay_pcm_frames} frames, ${cfg.channels} channels'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	length :: if cfg.max_delay_pcm_frames > cfg.delay_pcm_frames { cfg.max_delay_pcm_frames } else { cfg.delay_pcm_frames }
	return &Delay{
		config:     DelayConfig{
			...cfg
			allocator: alloc
		}
		buffer:     []f32{len: length * cfg.channels, @allocator: alloc}
		length:     length
		@allocator: alloc
	}
}

// free frees `d`.
pub fn (d &Delay) free() {
	alloc :: d.config.allocator
	d.buffer.free()
	alloc.free(d)
}

// set_delay sets delay to `pcm_frames` up to the allocated length.
pub fn (d &Delay) set_delay(pcm_frames int) {
	d.config.delay_pcm_frames = if pcm_frames < 1 {
		1
	} else if pcm_frames > d.length {
		d.length
	} else {
		pcm_frames
	}
}

// set_decay sets feedback of `d`.
pub fn (d &Delay) set_decay(decay f32) {
	d.config.decay = decay
}

// set_wet sets volume of the delayed signal.
pub fn (d &Delay) set_wet(wet f32) {
	d.config.wet = wet
}

// set_dry sets volume of the direct signal.
pub fn (d &Delay) set_dry(dry f32) {
	d.config.dry = dry
}

// process processes `pcm_frames` frames from `src` to `dst` with echo. `src` and `dst` may be the same buffer.
pub fn (d &Delay) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: d.config.channels
	cfg :: d.config
	for f in 0..pcm_frames {
		read :: (d.cursor - cfg.delay_pcm_frames + d.length) % d.length
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			x :: src[i]
			delayed :: d.buffer[read * ch_count + ch]
			feedback_ch :: if cfg.ping_pong && ch_count == 2 { 1 - ch } else { ch }
			feedback :: d.buffer[read * ch_count + feedback_ch] * cfg.decay
			d.buffer[d.cursor * ch_count + ch] = x + feedback
			dst[i] = if cfg.delay_start { delayed * cfg.wet } else { x * cfg.dry + delayed * cfg.wet }
		}
		d.cursor = (d.cursor + 1) % d.length
	}
}

@[params]
pub struct ReverbConfig {
	channels    int = 2
	sample_rate int = c_default_sample_rate
	room_size   f32 = f32(0.5) // 0.0..1.0
	damping     f32 = f32(0.5) // 0.0..1.0
	width       f32 = f32(1.0) // stereo width of reverb in 0.0..1.0
	wet         f32 = f32(0.33)
	dry         f32 = f32(1.0)
	freeze      bool // infinite reverb with muted input
	allocator   mem.Allocator
}

c_reverb_combs :: 8
c_reverb_allpasses :: 4
c_reverb_comb_tunings :: [8]int{
	// comb delays in frames at 44.1 kHz
	1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617,
}
c_reverb_allpass_tunings :: [4]int{
	// allpass delays in frames at 44.1 kHz
	556, 441, 341, 225,
}
c_reverb_stereo_spread :: 23 // extra frames of the delays of each next channel

// DelayLine delays samples by `len` samples
struct DelayLine {
	offset int
	len    int // `len` samples at `offset`
	pos    int // wraps `pos` to `0` at `len`
}

// Reverb is a Freeverb style Schroeder-Moorer reverb with 8 damped combs and 4 allpasses per channel.
pub struct Reverb {
	config     ReverbConfig
	buffer     []f32
	combs      [c_max_channels][c_reverb_combs]DelayLine
	comb_store [c_max_channels][c_reverb_combs]f32
	allpasses  [c_max_channels][c_reverb_allpasses]DelayLine
}

// new_reverb returns a heap allocated reverb of `cfg`.
pub fn new_reverb(cfg ReverbConfig) !&Reverb {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported reverb format'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	scale :: f64(cfg.sample_rate) / 44100.0
	r := &Reverb{
		config:     ReverbConfig{
			...cfg
			allocator: alloc
		}
		@allocator: alloc
	}
	total := 0
	for ch in 0..cfg.channels {
		spread :: ch * c_reverb_stereo_spread
		for k in 0..c_reverb_combs {
			len :: int(f64(c_reverb_comb_tunings[k] + spread) * scale) + 1
			r.combs[ch][k] = DelayLine{
				offset: total
				len:    len
			}
			total += len
		}
		for k in 0..c_reverb_allpasses {
			len :: int(f64(c_reverb_allpass_tunings[k] + spread) * scale) + 1
			r.allpasses[ch][k] = DelayLine{
				offset: total
				len:    len
			}
			total += len
		}
	}
	r.buffer = []f32{len: total, @allocator: alloc}
	return r
}

// free frees `r`.
pub fn (r &Reverb) free() {
	alloc :: r.config.allocator
	r.buffer.free()
	alloc.free(r)
}

// set_room_size sets room size to a value in 0.0..1.0.
pub fn (r &Reverb) set_room_size(room_size f32) {
	r.config.room_size = room_size
}

// set_damping sets damping to a value in 0.0..1.0.
pub fn (r &Reverb) set_damping(damping f32) {
	r.config.damping = damping
}

// set_wet sets volume of the reverb.
pub fn (r &Reverb) set_wet(wet f32) {
	r.config.wet = wet
}

// set_dry sets volume of the direct signal.
pub fn (r &Reverb) set_dry(dry f32) {
	r.config.dry = dry
}

// process processes `pcm_frames` frames from `src` to `dst` with the reverb. `src` and `dst` may be the same buffer.
pub fn (r &Reverb) process(dst &f32, src &f32, pcm_frames int) {
	cfg :: r.config
	ch_count :: cfg.channels
	feedback :: if cfg.freeze { f32(1.0) } else { cfg.room_size * f32(0.28) + f32(0.7) }
	damp :: if cfg.freeze { f32(0.0) } else { cfg.damping * f32(0.4) }
	input_gain :: if cfg.freeze { f32(0.0) } else { f32(0.015) }
	wet :: cfg.wet * f32(3.0)
	wet1 :: wet * (cfg.width / f32(2.0) + f32(0.5))
	wet2 :: wet * ((f32(1.0) - cfg.width) / f32(2.0))
	outs := [c_max_channels]f32{}
	for f in 0..pcm_frames {
		input := f32(0.0)
		for ch in 0..ch_count {
			input += src[f * ch_count + ch]
		}
		input *= input_gain
		for ch in 0..ch_count {
			out := f32(0.0)
			for k in 0..c_reverb_combs {
				line := &r.combs[ch][k]
				at :: line.offset + line.pos
				y :: r.buffer[at]
				r.comb_store[ch][k] = y * (f32(1.0) - damp) + r.comb_store[ch][k] * damp
				r.buffer[at] = input + r.comb_store[ch][k] * feedback
				line.pos++
				if line.pos >= line.len {
					line.pos = 0
				}
				out += y
			}
			for k in 0..c_reverb_allpasses {
				line := &r.allpasses[ch][k]
				at :: line.offset + line.pos
				buffered :: r.buffer[at]
				r.buffer[at] = out + buffered * f32(0.5)
				out = buffered - out
				line.pos++
				if line.pos >= line.len {
					line.pos = 0
				}
			}
			outs[ch] = out
		}
		for ch in 0..ch_count {
			other :: if ch_count == 1 { ch } else { ch ^ 1 }
			partner :: if other < ch_count { other } else { ch }
			i :: f * ch_count + ch
			dst[i] = outs[ch] * wet1 + outs[partner] * wet2 + src[i] * cfg.dry
		}
	}
}

// ChorusConfig configures `new_chorus`.
// NOTE: for a flanger effect set short `delay_ms` with `feedback`
@[params]
pub struct ChorusConfig {
	channels    int = 2
	sample_rate int = c_default_sample_rate
	delay_ms    f32 = f32(15.0) // center delay
	depth_ms    f32 = f32(5.0) // modulation around the center delay
	rate_hz     f32 = f32(0.8)
	feedback    f32
	wet         f32 = f32(0.5)
	dry         f32 = f32(1.0)
	allocator   mem.Allocator
}

// Chorus is a chorus or flanger
pub struct Chorus {
	config ChorusConfig
	buffer []f32
	length int
	cursor int
	phase  f64
}

// new_chorus returns a heap allocated chorus of `cfg`.
pub fn new_chorus(cfg ChorusConfig) !&Chorus {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported chorus format'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	length :: int(f64(cfg.delay_ms + cfg.depth_ms) * f64(cfg.sample_rate) / 1000.0) + 4
	return &Chorus{
		config:     ChorusConfig{
			...cfg
			allocator: alloc
		}
		buffer:     []f32{len: length * cfg.channels, @allocator: alloc}
		length:     length
		@allocator: alloc
	}
}

// free frees `c`.
pub fn (c &Chorus) free() {
	alloc :: c.config.allocator
	c.buffer.free()
	alloc.free(c)
}

// process processes `pcm_frames` frames from `src` to `dst` with the chorus. `src` and `dst` may be the same buffer.
pub fn (c &Chorus) process(dst &f32, src &f32, pcm_frames int) {
	cfg :: c.config
	ch_count :: cfg.channels
	pcm_frames_per_ms :: f64(cfg.sample_rate) / 1000.0
	phase_step :: f64(cfg.rate_hz) / f64(cfg.sample_rate)
	for f in 0..pcm_frames {
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			lfo :: math.sin(c_tau * (c.phase + f64(ch) / f64(ch_count)))
			delay := (f64(cfg.delay_ms) + f64(cfg.depth_ms) * lfo) * pcm_frames_per_ms
			if delay < 1.0 {
				delay = 1.0
			}
			if delay > f64(c.length - 2) {
				delay = f64(c.length - 2)
			}
			// linear interpolation between the two frames around the delay
			pos :: f64(c.cursor) - delay + f64(c.length)
			whole :: int(pos)
			frac :: f32(pos - f64(whole))
			a :: c.buffer[(whole % c.length) * ch_count + ch]
			b :: c.buffer[((whole + 1) % c.length) * ch_count + ch]
			delayed :: a + (b - a) * frac
			x :: src[i]
			c.buffer[c.cursor * ch_count + ch] = x + delayed * cfg.feedback
			dst[i] = x * cfg.dry + delayed * cfg.wet
		}
		c.cursor = (c.cursor + 1) % c.length
		c.phase += phase_step
		if c.phase >= 1.0 {
			c.phase -= 1.0
		}
	}
}

c_phaser_stages :: 6

// PhaserConfig configures `make_phaser`.
@[params]
pub struct PhaserConfig {
	channels    int = 2
	sample_rate int = c_default_sample_rate
	min_hz      f32 = f32(300.0)
	max_hz      f32 = f32(2500.0)
	rate_hz     f32 = f32(0.5)
	feedback    f32 = f32(0.5)
	mix         f32 = f32(0.5)
}

// Phaser sweeps the notches of 6 first order allpass stages with a sine LFO.
pub struct Phaser {
	config   PhaserConfig
	state    [c_max_channels][c_phaser_stages]f32
	last_out [c_max_channels]f32
	phase    f64
}

// make_phaser returns a phaser of `cfg`.
pub fn make_phaser(cfg PhaserConfig) !Phaser {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported phaser format'@error)
	}
	return Phaser{
		config: cfg
	}
}

// process processes `pcm_frames` frames from `src` to `dst` with the phaser. `src` and `dst` may be the same buffer.
pub fn (p &Phaser) process(dst &f32, src &f32, pcm_frames int) {
	cfg :: p.config
	ch_count :: cfg.channels
	phase_step :: f64(cfg.rate_hz) / f64(cfg.sample_rate)
	for f in 0..pcm_frames {
		lfo :: (math.sin(c_tau * p.phase) + 1.0) * 0.5
		freq :: f64(cfg.min_hz) + f64(cfg.max_hz - cfg.min_hz) * lfo
		t :: math.tan(c_pi * freq / f64(cfg.sample_rate))
		coeff :: f32((t - 1.0) / (t + 1.0))
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			x :: src[i]
			y := x + p.last_out[ch] * cfg.feedback
			for k in 0..c_phaser_stages {
				// first order allpass in direct form
				s :: p.state[ch][k]
				out :: coeff * y + s
				p.state[ch][k] = y - coeff * out
				y = out
			}
			p.last_out[ch] = y
			dst[i] = x * (f32(1.0) - cfg.mix) + y * cfg.mix
		}
		p.phase += phase_step
		if p.phase >= 1.0 {
			p.phase -= 1.0
		}
	}
}

@[params]
pub struct CompressorConfig {
	channels     int = 2
	sample_rate  int = c_default_sample_rate
	threshold_db f32 = f32(-18.0)
	ratio        f32 = f32(4.0) // NOTE: `1000.0` and up acts as a limiter
	knee_db      f32 = f32(6.0)
	attack_ms    f32 = f32(10.0)
	release_ms   f32 = f32(100.0)
	makeup_db    f32
}

// Compressor for reducing the dynamic range above `threshold_db` (all channels linked)
pub struct Compressor {
	config            CompressorConfig
	attack_coeff      f32
	release_coeff     f32
	envelope_db       f32 // smoothed gain reduction
	gain_reduction_db f32 // gain reduction of the last frame for meters
}

// make_compressor returns a compressor of `cfg`.
pub fn make_compressor(cfg CompressorConfig) !Compressor {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 || cfg.ratio < f32(1.0) {
		return error('audio: unsupported compressor configuration'@error)
	}
	c := Compressor{}
	c.configure(cfg)
	return c
}

// make_limiter returns a fast compressor with an infinite ratio at `ceiling_db`.
pub fn make_limiter(channels int, sample_rate int, ceiling_db f32) !Compressor {
	return make_compressor(
		channels:     channels
		sample_rate:  sample_rate
		threshold_db: ceiling_db
		ratio:        f32(1.0e6)
		knee_db:      f32(0.0)
		attack_ms:    f32(0.1)
		release_ms:   f32(50.0)
	)
}

// configure configures the parameters of `c` and keeps its state.
pub fn (c &Compressor) configure(cfg CompressorConfig) {
	c.config = cfg
	c.attack_coeff = time_coeff(cfg.attack_ms, cfg.sample_rate)
	c.release_coeff = time_coeff(cfg.release_ms, cfg.sample_rate)
}

// time_coeff returns the one pole smoothing coefficient of a time constant of `ms` milliseconds.
fn time_coeff(ms f32, sample_rate int) f32 {
	if ms <= f32(0.0) {
		return f32(0.0)
	}
	return f32(math.exp(-1.0 / (f64(ms) * 0.001 * f64(sample_rate))))
}

// static_gain_db returns the gain reduction in dB of `c` for an input level of `level_db`.
fn (c &Compressor) static_gain_db(level_db f32) f32 {
	cfg :: c.config
	over :: level_db - cfg.threshold_db
	slope :: f32(1.0) - f32(1.0) / cfg.ratio
	half_knee :: cfg.knee_db / f32(2.0)
	if cfg.knee_db > f32(0.0) && over > -half_knee && over < half_knee {
		x :: over + half_knee
		return slope * x * x / (f32(2.0) * cfg.knee_db)
	}
	if over <= f32(0.0) {
		return f32(0.0)
	}
	return slope * over
}

// process processes `pcm_frames` frames from `src` to `dst` with the compression. `src` and `dst` may be the same buffer.
pub fn (c &Compressor) process(dst &f32, src &f32, pcm_frames int) {
	c.process_sidechain(dst, src, src, pcm_frames)
}

// process_sidechain processes `pcm_frames` frames from `src` to `dst` with compression by the level of `key`.
// `key` has the same format as `src`.
pub fn (c &Compressor) process_sidechain(dst &f32, src &f32, key &f32, pcm_frames int) {
	ch_count :: c.config.channels
	makeup :: db_to_linear(c.config.makeup_db)
	for f in 0..pcm_frames {
		peak := f32(0.0)
		for ch in 0..ch_count {
			v := key[f * ch_count + ch]
			if v < f32(0.0) {
				v = -v
			}
			if v > peak {
				peak = v
			}
		}
		level_db :: if peak > f32(1.0e-6) { linear_to_db(peak) } else { f32(-120.0) }
		target :: c.static_gain_db(level_db)
		coeff :: if target > c.envelope_db { c.attack_coeff } else { c.release_coeff }
		c.envelope_db = target + (c.envelope_db - target) * coeff
		gain :: db_to_linear(-c.envelope_db) * makeup
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			dst[i] = src[i] * gain
		}
	}
	c.gain_reduction_db = c.envelope_db
}

pub enum DistortionType {
	soft_clip // tanh saturation
	hard_clip
	foldback
	bitcrush // `bits` resolution with samples kept for `downsample` frames
}

pub struct Distortion {
	channels        int = 2
	distortion_type DistortionType = .soft_clip
	drive           f32 = f32(1.0) // input gain
	output          f32 = f32(1.0) // output gain
	mix             f32 = f32(1.0)
	bits            int = 8
	downsample      int = 1
	held            [c_max_channels]f32
	hold_count      int
}

// process processes `pcm_frames` frames from `src` to `dst` with the distortion. `src` and `dst` may be the same buffer.
pub fn (d &Distortion) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: d.channels
	levels :: f32(int(1) << (if d.bits < 1 { 1 } else if d.bits > 24 { 24 } else { d.bits }))
	for f in 0..pcm_frames {
		if d.distortion_type == .bitcrush {
			if d.hold_count <= 0 {
				for ch in 0..ch_count {
					v :: src[f * ch_count + ch] * d.drive
					d.held[ch] = math.floorf(v * levels / f32(2.0) + f32(0.5)) / (levels / f32(2.0))
				}
				d.hold_count = if d.downsample < 1 { 1 } else { d.downsample }
			}
			d.hold_count--
		}
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			x :: src[i]
			v :: x * d.drive
			shaped :: match d.distortion_type {
				.soft_clip {
					math.tanhf(v)
				}
				.hard_clip {
					clampf(v, f32(-1.0), f32(1.0))
				}
				.foldback {
					fold(v)
				}
				.bitcrush {
					d.held[ch]
				}
			}
			dst[i] = (x * (f32(1.0) - d.mix) + shaped * d.mix) * d.output
		}
	}
}

fn fold(v f32) f32 {
	x := v
	for x > f32(1.0) || x < f32(-1.0) {
		if x > f32(1.0) {
			x = f32(2.0) - x
		} else {
			x = f32(-2.0) - x
		}
	}
	return x
}

// PitchShifterConfig configures `new_pitch_shifter`.
@[params]
pub struct PitchShifterConfig {
	channels    int = 2
	sample_rate int = c_default_sample_rate
	semitones   f32
	window_ms   f32 = f32(50.0)
	mix         f32 = f32(1.0)
	allocator   mem.Allocator
}

// PitchShifter changes the pitch with two crossfaded delay taps.
// NOTE: tempo is not affected
pub struct PitchShifter {
	config PitchShifterConfig
	buffer []f32
	length int
	cursor int
	phase  f64
	ratio  f64
}

// new_pitch_shifter returns a heap allocated pitch shifter of `cfg`.
pub fn new_pitch_shifter(cfg PitchShifterConfig) !&PitchShifter {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 || cfg.window_ms <= f32(0.0) {
		return error('audio: unsupported pitch shifter configuration'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	length :: int(f64(cfg.window_ms) * f64(cfg.sample_rate) / 1000.0) + 2
	p := &PitchShifter{
		config:     PitchShifterConfig{
			...cfg
			allocator: alloc
		}
		buffer:     []f32{len: length * cfg.channels, @allocator: alloc}
		length:     length
		@allocator: alloc
	}
	p.set_semitones(cfg.semitones)
	return p
}

// free frees `p`.
pub fn (p &PitchShifter) free() {
	alloc :: p.config.allocator
	p.buffer.free()
	alloc.free(p)
}

// set_semitones sets pitch shift to `semitones`.
pub fn (p &PitchShifter) set_semitones(semitones f32) {
	p.config.semitones = semitones
	p.ratio = math.pow(2.0, f64(semitones) / 12.0)
}

// process processes `pcm_frames` frames from `src` to `dst` with the pitch shift.
// `src` and `dst` may be the same buffer.
pub fn (p &PitchShifter) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: p.config.channels
	window :: f64(p.length - 2)
	// taps move through the window at `1 - ratio` frames per frame
	phase_step :: (1.0 - p.ratio) / window
	for f in 0..pcm_frames {
		phase2 := p.phase + 0.5
		if phase2 >= 1.0 {
			phase2 -= 1.0
		}
		gain1 :: f32(1.0 - math.abs(2.0 * p.phase - 1.0))
		gain2 :: f32(1.0 - math.abs(2.0 * phase2 - 1.0))
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			x :: src[i]
			p.buffer[p.cursor * ch_count + ch] = x
			shifted :: p.tap(ch, p.phase * window) * gain1 + p.tap(ch, phase2 * window) * gain2
			dst[i] = x * (f32(1.0) - p.config.mix) + shifted * p.config.mix
		}
		p.cursor = (p.cursor + 1) % p.length
		p.phase += phase_step
		if p.phase >= 1.0 {
			p.phase -= 1.0
		} else if p.phase < 0.0 {
			p.phase += 1.0
		}
	}
}

// tap returns the interpolated sample of channel `ch` `delay` frames back.
fn (p &PitchShifter) tap(ch int, delay f64) f32 {
	pos :: f64(p.cursor) - delay + f64(p.length)
	whole :: int(pos)
	frac :: f32(pos - f64(whole))
	ch_count :: p.config.channels
	a :: p.buffer[(whole % p.length) * ch_count + ch]
	b :: p.buffer[((whole + 1) % p.length) * ch_count + ch]
	return a + (b - a) * frac
}

// Tremolo modulates the volume with a sine LFO of `rate_hz` and `depth` in 0.0..1.0.
pub struct Tremolo {
	channels    int = 2
	sample_rate int = c_default_sample_rate
	rate_hz     f32 = f32(5.0)
	depth       f32 = f32(0.5)
	phase       f64
}

// process processes `pcm_frames` frames from `src` to `dst` with the tremolo. `src` and `dst` may be the same buffer.
pub fn (t &Tremolo) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: t.channels
	phase_step :: f64(t.rate_hz) / f64(t.sample_rate)
	for f in 0..pcm_frames {
		gain :: f32(1.0) - t.depth * f32((1.0 - math.cos(c_tau * t.phase)) * 0.5)
		for ch in 0..ch_count {
			i :: f * ch_count + ch
			dst[i] = src[i] * gain
		}
		t.phase += phase_step
		if t.phase >= 1.0 {
			t.phase -= 1.0
		}
	}
}
