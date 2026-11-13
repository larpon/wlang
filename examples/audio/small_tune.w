// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A small W tune produced by pure code using the `audio` module.
//
// Usage: wlang -b c run examples/audio/small_tune.w [play | save <file.wav|.flac|.mp3|.ogg>]
$import audio
$import math
$import time

c_bpm :: 126.0
c_beats_per_bar :: 4
c_intro_bars :: 4
c_drop_bars :: 8 // bars after intro
c_voices :: 24
c_tail_seconds :: 3 // reverb and echo tail
c_tau :: 6.28318530717958647692

c_chords :: [16]string{'C', 'G', 'Am', 'F', 'C', 'G', 'Am', 'F', 'C', 'G', 'Am', 'F', 'F', 'G', 'C', 'C'}

c_melody :: [16]string{
	'R:4', 'R:4',
	'R:4', 'R:4',
	'E5:0.5 G5:0.5 R:0.5 G5:0.5 A5:0.5 G5:0.5 E5:1', 'D5:0.5 D5:0.5 R:0.5 B4:0.5 D5:1 G5:1',
	'E5:0.5 E5:0.5 R:0.5 C5:0.5 E5:0.5 A5:1.5', 'A5:0.5 G5:0.5 F5:0.5 E5:0.5 F5:1 C5:1',
	'E5:0.5 G5:0.5 R:0.5 G5:0.5 C6:0.5 B5:0.5 G5:1', 'B5:0.5 A5:0.5 G5:0.5 D5:0.5 G5:1 B5:1',
	'C6:0.5 B5:0.5 A5:0.5 E5:0.5 A5:1 C6:1', 'A5:0.75 G5:0.75 F5:0.5 E5:2',
	'F5:0.5 A5:0.5 C6:0.5 A5:0.5 F5:0.5 A5:0.5 C6:1', 'G5:0.5 B5:0.5 D6:0.5 B5:0.5 G5:0.5 B5:0.5 D6:1',
	'E6:1 D6:0.5 C6:0.5 G5:1 E5:1', 'C6:4',
}

enum Mode {
	usage
	play
	save
}

enum InstrumentKind {
	lead
	pad
	pluck
	bass
	kick
	clap
	hat
	open_hat
	crash
}

struct Event {
	start    i64 // frame
	length   i64
	freq     f64
	velocity f32
}

struct Voice {
	is_active bool
	freq      f64
	phase     f64
	phase2    f64
	phase3    f64
	age       i64
	length    i64
	velocity  f32
	noise     f32 // last noise sample for the high pass of noise instruments
}

struct Instrument {
	kind        InstrumentKind
	sample_rate int
	pan         f32 // -1.0 (left) to 1.0 (right)
	events      []Event
	next        int
	voices      [c_voices]Voice
	rng         audio.LCG
}

fn letter_semitone(letter u8) int {
	return match letter {
		`C` { 0 }
		`D` { 2 }
		`E` { 4 }
		`F` { 5 }
		`G` { 7 }
		`A` { 9 }
		else { 11 }
	}
}

// midi_note returns the MIDI number of a note name like `C5`, `F#4` or `Bb3`.
fn midi_note(name string) int {
	semitone := letter_semitone(name[0])
	i := 1
	if name[i] == `#` {
		semitone++
		i++
	} else if name[i] == `b` {
		semitone--
		i++
	}
	octave :: int(name[i] - `0`)
	return 12 * (octave + 1) + semitone
}

fn note_freq(note int) f64 {
	return 440.0 * math.pow(2.0, f64(note - 69) / 12.0)
}

fn chord_notes(chord string) [3]int {
	root :: 12 * 4 + letter_semitone(chord[0])
	third :: if chord.ends_with('m') { 3 } else { 4 }
	return [3]int{root, root + third, root + 7}
}

fn parse_beats(s string) f64 {
	whole := 0.0
	frac := 0.0
	scale := 1.0
	after_point := false
	for c in s {
		if c == `.` {
			after_point = true
		} else if after_point {
			scale /= 10.0
			frac += f64(c - `0`) * scale
		} else {
			whole = whole * 10.0 + f64(c - `0`)
		}
	}
	return whole + frac
}

struct Score {
	pcm_frames_per_beat f64
	lead                []Event
	pad                 []Event
	pluck               []Event
	bass                []Event
	kick                []Event
	clap                []Event
	hat                 []Event
	open_hat            []Event
	crash               []Event
}

fn (s &Score) pcm_frame(beat f64) i64 {
	return i64(beat * s.pcm_frames_per_beat)
}

fn (s &Score) note(beat f64, beats f64, freq f64, velocity f32) Event {
	return Event{
		start:    s.pcm_frame(beat)
		length:   s.pcm_frame(beats)
		freq:     freq
		velocity: velocity
	}
}

fn make_score(sample_rate int) Score {
	s := Score{
		pcm_frames_per_beat: 60.0 / c_bpm * f64(sample_rate)
		lead:                []Event{}
		pad:                 []Event{}
		pluck:               []Event{}
		bass:                []Event{}
		kick:                []Event{}
		clap:                []Event{}
		hat:                 []Event{}
		open_hat:            []Event{}
		crash:               []Event{}
	}
	beat := 0.0
	for bar_notes in c_melody {
		for token in bar_notes.split(' ') {
			name :: token.all_before(':')
			beats :: parse_beats(token.all_after(':'))
			if name != 'R' {
				s.lead << s.note(beat, beats * 0.85, note_freq(midi_note(name)), f32(0.16))
			}
			beat += beats
		}
	}
	bar_beats :: f64(c_beats_per_bar)
	arp :: [8]int{0, 1, 2, 3, 4, 3, 2, 1}
	for bar, chord in c_chords {
		at :: f64(bar) * bar_beats
		notes :: chord_notes(chord)
		is_intro :: bar < c_intro_bars
		is_last :: bar == c_chords.len - 1
		for note in notes {
			s.pad << s.note(at, bar_beats * 0.97, note_freq(note + 12), f32(0.035))
		}
		if bar % 4 == 0 && !is_intro {
			s.crash << s.note(at, 2.0, 0.0, f32(0.14))
		}
		if is_last {
			s.kick << s.note(at, 1.0, 0.0, f32(0.9))
			s.crash << s.note(at, 4.0, 0.0, f32(0.18))
			s.bass << s.note(at, 3.0, note_freq(notes[0] - 12), f32(0.3))
			continue
		}

		for step in 0..16 {
			k :: arp[step % 8]
			note :: notes[k % 3] + 12 * (1 + k / 3)
			velocity :: if step % 4 == 0 { f32(0.1) } else { f32(0.07) }
			s.pluck << s.note(at + f64(step) * 0.25, 0.2, note_freq(note), velocity)
		}
		for step in 0..16 {
			s.hat << s.note(at + f64(step) * 0.25, 0.1, 0.0, if step % 2 == 0 { f32(0.05) } else { f32(0.03) })
		}
		if is_intro {
			s.bass << s.note(at, 3.9, note_freq(notes[0] - 12), f32(0.2))
			if bar == c_intro_bars - 1 {
				for step in 0..16 {
					s.clap << s.note(at + f64(step) * 0.25, 0.2, 0.0, f32(0.05 + 0.2 * f64(step) / 16.0))
				}
			}
			continue
		}
		for b in 0..c_beats_per_bar {
			s.kick << s.note(at + f64(b), 0.5, 0.0, f32(0.9))
			if b % 2 == 1 {
				s.clap << s.note(at + f64(b), 0.3, 0.0, f32(0.3))
			}
			s.open_hat << s.note(at + f64(b) + 0.5, 0.25, 0.0, f32(0.06))

			s.bass << s.note(at + f64(b) + 0.5, 0.45, note_freq(notes[0] - 12), f32(0.32))
			if b % 2 == 1 {
				s.bass << s.note(at + f64(b) + 0.75, 0.2, note_freq(notes[0]), f32(0.22))
			}
		}
	}
	return s
}

fn envelope(age i64, length i64, attack i64, decay i64, sustain f32, release i64) f32 {
	if age < attack {
		return f32(age) / f32(attack)
	}
	if age < length {
		into :: age - attack
		if into < decay {
			return f32(1.0) - (f32(1.0) - sustain) * f32(into) / f32(decay)
		}
		return sustain
	}
	after :: age - length
	if after >= release {
		return f32(0.0)
	}

	held :: length - attack
	level :: if held < decay { f32(1.0) - (f32(1.0) - sustain) * f32(held) / f32(decay) } else { sustain }
	return level * (f32(1.0) - f32(after) / f32(release))
}

// saw returns a sawtooth of -1.0..1.0 at phase `t`.
@[inline]
fn saw(t f64) f64 {
	return 2.0 * (t - math.floor(t)) - 1.0
}

fn (inst &Instrument) voice_sample(v &Voice) f32 {
	rate :: f64(inst.sample_rate)
	ms :: i64(rate / 1000.0)
	sample := 0.0
	gain := f32(0.0)
	match inst.kind {
		.lead {
			depth :: if v.age > 150 * ms { 0.005 } else { 0.0 }
			vibrato :: 1.0 + depth * math.sin(c_tau * 6.0 * f64(v.age) / rate)
			v.phase += v.freq * vibrato / rate
			v.phase2 += v.freq * vibrato * 1.004 / rate
			square :: if v.phase2 - math.floor(v.phase2) < 0.5 { 1.0 } else { -1.0 }
			sample = saw(v.phase) * 0.5 + square * 0.3
			gain = envelope(v.age, v.length, 5 * ms, 150 * ms, f32(0.75), 90 * ms)
		}
		.pad {
			v.phase += v.freq / rate
			v.phase2 += v.freq * 1.0072 / rate
			v.phase3 += v.freq * 0.9931 / rate
			sample = (saw(v.phase) + saw(v.phase2) + saw(v.phase3)) / 3.0
			gain = envelope(v.age, v.length, 40 * ms, 300 * ms, f32(0.85), 250 * ms)
		}
		.pluck {
			v.phase += v.freq / rate
			v.phase2 += v.freq * 2.003 / rate
			sample = saw(v.phase) * 0.6 + math.sin(c_tau * v.phase2) * 0.4
			gain = envelope(v.age, v.length, 2 * ms, 120 * ms, f32(0.0), 40 * ms)
		}
		.bass {
			v.phase += v.freq / rate
			sample = saw(v.phase) * 0.45 + math.sin(c_tau * v.phase * 0.5) * 0.7
			gain = envelope(v.age, v.length, 3 * ms, 120 * ms, f32(0.7), 40 * ms)
		}
		.kick {
			sweep :: 48.0 + 112.0 * math.exp(-f64(v.age) / (rate * 0.025))
			v.phase += sweep / rate
			sample = math.sin(c_tau * v.phase)
			if v.age < 3 * ms {
				sample += f64(inst.rng.next_f32()) * 0.3
			}
			gain = f32(math.exp(-f64(v.age) / (rate * 0.15)))
		}
		.clap {
			noise :: inst.rng.next_f32()
			sample = f64(noise - v.noise * f32(0.5))
			v.noise = noise
			gain = if v.age < 24 * ms {
				f32(math.exp(-f64(v.age % (8 * ms)) / (rate * 0.003)))
			} else {
				f32(math.exp(-f64(v.age - 24 * ms) / (rate * 0.07)))
			}
		}
		.hat, .open_hat {
			noise :: inst.rng.next_f32()
			sample = f64(noise - v.noise)
			v.noise = noise
			decay :: if inst.kind == .hat { 0.015 } else { 0.07 }
			gain = f32(math.exp(-f64(v.age) / (rate * decay)))
		}
		.crash {
			noise :: inst.rng.next_f32()
			sample = f64(noise - v.noise) * 0.7
			v.noise = noise
			gain = f32(math.exp(-f64(v.age) / (rate * 0.7)))
		}
	}
	v.age++
	if v.age > v.length + inst.sample_rate {
		v.is_active = false
	}
	return f32(sample) * gain * v.velocity
}

fn instrument_process(n &audio.Node, inputs &&f32, outputs &&f32, pcm_frames int) {
	inst := &Instrument(n.user_data)
	out := outputs[0]
	gains :: audio.pan_gains(inst.pan)
	for f in 0..pcm_frames {
		now :: n.get_time() + i64(f)
		for inst.next < inst.events.len && inst.events[inst.next].start <= now {
			event :: inst.events[inst.next]
			for k in 0..c_voices {
				if !inst.voices[k].is_active {
					inst.voices[k] = Voice{
						is_active: true
						freq:      event.freq
						length:    event.length
						velocity:  event.velocity
					}
					break
				}
			}
			inst.next++
		}
		sum := f32(0.0)
		for k in 0..c_voices {
			if inst.voices[k].is_active {
				sum += inst.voice_sample(&inst.voices[k])
			}
		}
		out[f * 2] = sum * gains[0]
		out[f * 2 + 1] = sum * gains[1]
	}
}

struct Band {
	nodes   []&audio.Node
	master  &audio.Node
	limiter &audio.CompressorNode
	reverb  &audio.ReverbNode
	echo    &audio.DelayNode
	pump    &audio.CompressorNode
	bright  &audio.FilterNode
}

fn (b &Band) add_instrument(g &audio.NodeGraph, kind InstrumentKind, pan f32, events []Event) &audio.Node {
	inst := &Instrument{
		kind:        kind
		sample_rate: g.get_sample_rate()
		pan:         pan
		events:      events
	}
	for k in 0..c_voices {
		inst.voices[k] = Voice{}
	}
	node := g.new_node(input_bus_count: 0, user_data: inst, process: instrument_process, label: '${kind}') or {
		panic(err.msg())
	}
	b.nodes << node
	return node
}

fn route(g &audio.NodeGraph, node &audio.Node, target &audio.Node, reverb &audio.Node, send f32) {
	split := g.new_splitter_node(0, 2) or { panic(err.msg()) }
	node.attach(split.node) or { panic(err.msg()) }
	split.node.attach_output_bus(0, target, 0) or { panic(err.msg()) }
	split.node.attach_output_bus(1, reverb, 0) or { panic(err.msg()) }
	split.node.set_output_bus_volume(1, send)
}

fn new_band(g &audio.NodeGraph, score &Score) &Band {
	b := &Band{
		nodes:   []&audio.Node{}
		master:  g.new_node(label: 'master') or { panic(err.msg()) }
		limiter: g.new_compressor_node(threshold_db: -1.0, ratio: 1000.0, attack_ms: 0.0, release_ms: 60.0) or {
			panic(err.msg())
		}
		reverb:  g.new_reverb_node(room_size: 0.8, damping: 0.5, wet: 0.45, dry: 0.0) or { panic(err.msg()) }
		echo:    g.new_delay_node(delay_pcm_frames: int(score.pcm_frames_per_beat * 0.75), decay: 0.35, wet: 0.28) or {
			panic(err.msg())
		}
		pump:    g.new_compressor_node(threshold_db: -40.0, ratio: 10.0, knee_db: 0.0, attack_ms: 1.0, release_ms: 160.0) or {
			panic(err.msg())
		}
		bright:  g.new_filter_node(filter_type: .highshelf, cutoff: 7000.0, gain_db: 3.0) or { panic(err.msg()) }
	}
	b.master.attach(b.bright.node) or { panic(err.msg()) }
	b.bright.node.attach(b.limiter.node) or { panic(err.msg()) }
	b.limiter.node.attach(g.get_endpoint()) or { panic(err.msg()) }
	b.reverb.node.attach(b.master) or { panic(err.msg()) }

	pad := b.add_instrument(g, .pad, f32(0.0), score.pad)
	pluck := b.add_instrument(g, .pluck, f32(0.25), score.pluck)
	pad.attach(b.pump.node) or { panic(err.msg()) }
	pluck.attach(b.pump.node) or { panic(err.msg()) }
	route(g, b.pump.node, b.master, b.reverb.node, f32(0.4))
	kick := b.add_instrument(g, .kick, f32(0.0), score.kick)
	kick_split := g.new_splitter_node(0, 2) or { panic(err.msg()) }
	kick.attach(kick_split.node) or { panic(err.msg()) }
	kick_split.node.attach_output_bus(0, b.master, 0) or { panic(err.msg()) }
	kick_split.node.attach_output_bus(1, b.pump.node, 1) or { panic(err.msg()) }
	lead := b.add_instrument(g, .lead, f32(0.0), score.lead)
	lead.attach(b.echo.node) or { panic(err.msg()) }
	route(g, b.echo.node, b.master, b.reverb.node, f32(0.3))
	route(g, b.add_instrument(g, .bass, f32(0.0), score.bass), b.master, b.reverb.node, f32(0.0))
	route(g, b.add_instrument(g, .clap, f32(0.0), score.clap), b.master, b.reverb.node, f32(0.35))
	route(g, b.add_instrument(g, .hat, f32(0.35), score.hat), b.master, b.reverb.node, f32(0.05))
	route(g, b.add_instrument(g, .open_hat, f32(-0.3), score.open_hat), b.master, b.reverb.node, f32(0.1))
	route(g, b.add_instrument(g, .crash, f32(0.1), score.crash), b.master, b.reverb.node, f32(0.3))
	return b
}

fn main() {
	args := arguments(context.@allocator)
	mode :: match if args.len > 1 { args[1] } else { '' } {
		'play' { Mode.play }
		'save' { .save }
		else { .usage }
	}
	bars :: c_chords.len
	seconds :: f64(bars * c_beats_per_bar) * 60.0 / c_bpm
	println('Small W tune: ${bars} bars at ${int(c_bpm)} BPM, ${seconds:.1} s')
	if mode == .usage {
		println('usage: small_tune [play | save <file.wav|.flac|.mp3|.ogg>]')
		return
	}
	e := if mode == .play {
		audio.new_engine() or {
			println(err.msg())
			return
		}
	} else {
		audio.new_engine(no_device: true, channels: 2, sample_rate: 44100) or { panic(err.msg()) }
	}
	g := e.get_graph()
	score := make_score(e.get_sample_rate())
	band := new_band(g, &score)
	pcm_frames_per_bar :: score.pcm_frame(f64(c_beats_per_bar))
	total :: pcm_frames_per_bar * i64(bars) + i64(c_tail_seconds * e.get_sample_rate())
	if mode == .play {
		println('playing on ${e.get_device().context.backend_name()}')
		bar := -1
		for e.get_time() < total && e.pump(20 * time.millisecond) {
			now_bar :: int(e.get_time() / pcm_frames_per_bar)
			if now_bar != bar && now_bar < bars {
				bar = now_bar
				part :: if bar < c_intro_bars {
					'intro'
				} else if bar < c_intro_bars + c_drop_bars {
					'drop'
				} else {
					'finale'
				}
				println('bar ${bar + 1:2} ${c_chords[bar]:-2} ${part}')
			}
		}
	} else {
		if args.len < 3 {
			println('usage: small_tune save <file.wav|.flac|.mp3|.ogg>')
			return
		}
		enc := audio.new_encoder_to_file(args[2], encoding: .unknown, channels: 2, sample_rate: e.get_sample_rate()) or {
			panic(err.msg())
		}
		block := []f32{len: 1024 * 2}
		for e.get_time() < total {
			e.read(block.data, 1024)
			enc.write_f32(block.data, 1024) or { panic(err.msg()) }
		}
		enc.finish() or { panic(err.msg()) }
		println('saved ${enc.pcm_frames_written()} frames to ${args[2]}')
		enc.free()
		block.free()
	}
	for node in band.nodes {
		node.free()
	}
	e.free()
}
