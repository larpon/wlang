// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

c_reader_ratio_pcm_frames :: c_block_pcm_frames * 8 + 64 // buffered input frames (`SourceReader`)

// SourceReader reads `DataSource` with variable pitch and converts it to another channel count and sample rate.
pub struct SourceReader {
	source_channels      int
	source_rate          int
	channels_out         int
	rate_out             int
	converter            ChannelConverter
	resampler            &Resampler
	has_resampler        bool
	ratio                f64
	in_buffer            []f32
	in_buffer_pcm_frames int // frames in `in_buffer` not consumed by the resampler
	mid_buffer           []f32
	is_source_done       bool
	is_flushed           bool // zeros after end of source were flushed
	allocator            mem.Allocator
}

@[params]
pub struct SourceReaderConfig {
	source_format DataFormat
	channels_out  int = c_default_channels
	rate_out      int = c_default_sample_rate
	pitch         bool // resample even at equal rates for `read` pitch changes
	algorithm     ResampleAlgorithm = .linear
	mix_mode      ChannelMixMode = .rectangular
	allocator     mem.Allocator
}

// new_source_reader returns a heap allocated `SourceReader`.
pub fn new_source_reader(cfg SourceReaderConfig) !&SourceReader {
	fmt :: cfg.source_format
	if fmt.channels < 1 || fmt.channels > c_max_channels || fmt.sample_rate < 1 {
		return error('audio: unsupported source format ${fmt.channels} channels at ${fmt.sample_rate} Hz'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	r := &SourceReader{
		source_channels: fmt.channels
		source_rate:     fmt.sample_rate
		channels_out:    cfg.channels_out
		rate_out:        cfg.rate_out
		converter:       make_channel_converter(
			map_in:   default_channel_map(fmt.channels)
			map_out:  default_channel_map(cfg.channels_out)
			mix_mode: cfg.mix_mode
		)!
		resampler:       nil
		ratio:           f64(fmt.sample_rate) / f64(cfg.rate_out)
		mid_buffer:      []f32{len: c_block_pcm_frames * fmt.channels, @allocator: alloc}
		allocator:       alloc
		@allocator:      alloc
	}
	if cfg.pitch || fmt.sample_rate != cfg.rate_out {
		r.resampler = new_resampler(
			channels:        fmt.channels
			sample_rate_in:  fmt.sample_rate
			sample_rate_out: cfg.rate_out
			algorithm:       cfg.algorithm
			allocator:       alloc
		) or {
			r.mid_buffer.free()
			alloc.free(r)
			return err
		}
		r.has_resampler = true
		r.in_buffer = []f32{len: c_reader_ratio_pcm_frames * fmt.channels, @allocator: alloc}
	}
	return r
}

// free frees `r`.
pub fn (r &SourceReader) free() {
	alloc :: r.allocator
	if r.has_resampler {
		r.resampler.free()
		r.in_buffer.free()
	}
	r.mid_buffer.free()
	alloc.free(r)
}

// reset resets `r`.
pub fn (r &SourceReader) reset() {
	r.in_buffer_pcm_frames = 0
	r.is_source_done = false
	r.is_flushed = false
	if r.has_resampler {
		r.resampler.reset()
	}
}

// read reads `pcm_frames` converted frames of `ds` into `dst` at `pitch` and returns the `ReadResult`.
// NOTE: `pitch` of `2.0` is one octave up
pub fn (r &SourceReader) read(ds &DataSource, dst &f32, pcm_frames int, pitch f64) ReadResult {
	result := ReadResult{}
	cout :: r.channels_out
	cin :: r.source_channels
	if !r.has_resampler {
		for result.pcm_frames < pcm_frames {
			chunk :: if pcm_frames - result.pcm_frames < c_block_pcm_frames { pcm_frames - result.pcm_frames } else { c_block_pcm_frames }
			got :: ds.read(r.mid_buffer.data, chunk)
			r.converter.process(&dst[result.pcm_frames * cout], r.mid_buffer.data, got.pcm_frames)
			result.pcm_frames += got.pcm_frames
			result.looped = result.looped || got.looped
			if got.at_end {
				result.at_end = true
				break
			}
			if got.pcm_frames == 0 {
				break
			}
		}
		return result
	}
	ratio :: f64(r.source_rate) / f64(r.rate_out) * (if pitch > 0.0 { pitch } else { 1.0 })
	if ratio != r.ratio {
		r.resampler.set_ratio(ratio) or {}
		r.ratio = ratio
	}
	capacity :: r.in_buffer.len / cin
	for result.pcm_frames < pcm_frames {
		want :: if pcm_frames - result.pcm_frames < c_block_pcm_frames { pcm_frames - result.pcm_frames } else { c_block_pcm_frames }
		need := r.resampler.required_input_pcm_frames(want) + 1 - r.in_buffer_pcm_frames
		if need > capacity - r.in_buffer_pcm_frames {
			need = capacity - r.in_buffer_pcm_frames
		}
		if need > 0 && !r.is_source_done {
			got :: ds.read(&r.in_buffer[r.in_buffer_pcm_frames * cin], need)
			r.in_buffer_pcm_frames += got.pcm_frames
			result.looped = result.looped || got.looped
			if got.at_end || got.pcm_frames == 0 {
				r.is_source_done = true
			}
		}
		if r.is_source_done && !r.is_flushed && capacity - r.in_buffer_pcm_frames >= r.resampler.input_latency() {
			// push last frames of the source out of the resampler with zeroes
			tail :: r.resampler.input_latency()
			silence_f32(&r.in_buffer[r.in_buffer_pcm_frames * cin], i64(tail * cin))
			r.in_buffer_pcm_frames += tail
			r.is_flushed = true
		}
		res :: r.resampler.process(r.in_buffer.data, r.in_buffer_pcm_frames, r.mid_buffer.data, want)
		r.in_buffer_pcm_frames -= res.pcm_frames_in
		if r.in_buffer_pcm_frames > 0 && res.pcm_frames_in > 0 {
			mem.memmove(r.in_buffer.data, &r.in_buffer[res.pcm_frames_in * cin], isize(r.in_buffer_pcm_frames * cin * 4))
		}
		r.converter.process(&dst[result.pcm_frames * cout], r.mid_buffer.data, res.pcm_frames_out)
		result.pcm_frames += res.pcm_frames_out
		if res.pcm_frames_out == 0 {
			break
		}
	}
	if r.is_source_done && r.is_flushed && result.pcm_frames < pcm_frames {
		result.at_end = true
	}
	return result
}

// effect_node returns a node of one input and one output bus of `channels`, or of the graph channel count if `channels` is `0`.
fn (g &NodeGraph) effect_node(channels int, label string, state &void, process NodeProcessFn, cleanup NodeFreeFn) !&Node {
	cfg := NodeConfig{
		process:   process
		on_free:   cleanup
		user_data: state
		label:     label
	}
	cfg.input_channels[0] = channels
	cfg.output_channels[0] = channels
	return g.new_node(cfg)
}

fn (g &NodeGraph) channels_or(channels int) int {
	return if channels == 0 { g.channels } else { channels }
}

// DataSourceNode plays a `DataSource` converted to graph format
pub struct DataSourceNode {
	node          &Node
	source        &DataSource
	reader        &SourceReader
	pitch         f64 = 1.0
	is_at_end     bool
	on_end        fn (user_data &void, dsn &DataSourceNode) = nil // called on *audio thread*
	end_user_data &void
}

@[params]
pub struct DataSourceNodeConfig {
	channels  int // `0` means graph channel count
	pitch     bool // allow `pitch` changes
	algorithm ResampleAlgorithm = .linear
	label     string
}

// new_data_source_node returns a node that plays `source`.
// NOTE: `source` must outlive the returned node
pub fn (g &NodeGraph) new_data_source_node(source &DataSource, cfg DataSourceNodeConfig) !&DataSourceNode {
	alloc :: g.allocator
	channels :: g.channels_or(cfg.channels)
	dsn := &DataSourceNode{
		node:          nil
		source:        source
		reader:        new_source_reader(
			source_format: source.format()
			channels_out:  channels
			rate_out:      g.sample_rate
			pitch:         cfg.pitch
			algorithm:     cfg.algorithm
			allocator:     alloc
		)!
		end_user_data: nil
		@allocator:    alloc
	}
	node_cfg := NodeConfig{
		input_bus_count: 0
		user_data:       dsn
		label:           cfg.label
		process:         fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
			dsn := &DataSourceNode(n.user_data)
			out := outputs[0]
			r :: dsn.reader.read(dsn.source, out, pcm_frames, dsn.pitch)
			if r.pcm_frames < pcm_frames {
				silence_f32(&out[r.pcm_frames * dsn.reader.channels_out], i64((pcm_frames - r.pcm_frames) * dsn.reader.channels_out))
			}
			if r.at_end {
				dsn.is_at_end = true
				n.state = .stopped
				if dsn.on_end != nil {
					dsn.on_end(dsn.end_user_data, dsn)
				}
			}
		}
		on_free:         fn(n &Node) {
			dsn := &DataSourceNode(n.user_data)
			dsn.reader.free()
			n.graph.allocator.free(dsn)
		}
	}
	node_cfg.output_channels[0] = channels
	dsn.node = g.new_node(node_cfg) or {
		dsn.reader.free()
		alloc.free(dsn)
		return err
	}
	return dsn
}

// seek seeks `dsn` to `pcm_frame` and restarts if ended.
pub fn (dsn &DataSourceNode) seek(pcm_frame i64) ! {
	dsn.node.graph.lock()
	defer {
		dsn.node.graph.unlock()
	}
	dsn.source.seek(pcm_frame)!
	dsn.reader.reset()
	dsn.is_at_end = false
}

pub struct SplitterNode {
	node &Node
}

// new_splitter_node returns a splitter of `channels` to `outputs` output buses.
pub fn (g &NodeGraph) new_splitter_node(channels int, outputs int) !&SplitterNode {
	ch :: g.channels_or(channels)
	sn := &SplitterNode{
		node:       nil
		@allocator: g.allocator
	}
	cfg := NodeConfig{
		output_bus_count: outputs
		user_data:        sn
		label:            'splitter'
		process:          fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
			count :: i64(pcm_frames * n.inputs[0].channels)
			for b in 0..n.config.output_bus_count {
				copy_f32(outputs[b], inputs[0], count)
			}
		}
		on_free:          fn(n &Node) {
			n.graph.allocator.free(n.user_data)
		}
	}
	cfg.input_channels[0] = ch
	for b in 0..outputs {
		cfg.output_channels[b] = ch
	}
	sn.node = g.new_node(cfg)!
	return sn
}

// FilterNode is a low pass, high pass, band pass, notch, peaking EQ, shelf or all pass `Filter` node.
pub struct FilterNode {
	node   &Node
	filter Filter
}

// new_filter_node returns a filter node.
pub fn (g &NodeGraph) new_filter_node(cfg FilterConfig) !&FilterNode {
	channels :: g.channels_or(if cfg.channels == 2 { g.channels } else { cfg.channels })
	fnode := &FilterNode{
		node:       nil
		filter:     make_filter(FilterConfig{
			...cfg
			channels:    channels
			sample_rate: g.sample_rate
		})!
		@allocator: g.allocator
	}
	fnode.node = g.effect_node(channels, 'filter', fnode, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&FilterNode(n.user_data)).filter.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		n.graph.allocator.free(n.user_data)
	})!
	return fnode
}

// configure configures the parameters of the filter for "glitch free" EQ changes.
pub fn (fnode &FilterNode) configure(cfg FilterConfig) ! {
	fnode.filter.configure(FilterConfig{
		...cfg
		channels:    fnode.filter.config.channels
		sample_rate: fnode.filter.config.sample_rate
	})!
}

pub struct DelayNode {
	node  &Node
	delay &Delay
}

// new_delay_node returns a new delay node in graph format.
pub fn (g &NodeGraph) new_delay_node(cfg DelayConfig) !&DelayNode {
	dn := &DelayNode{
		node:       nil
		delay:      new_delay(DelayConfig{
			...cfg
			channels:    g.channels
			sample_rate: g.sample_rate
			allocator:   g.allocator
		})!
		@allocator: g.allocator
	}
	dn.node = g.effect_node(0, 'delay', dn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&DelayNode(n.user_data)).delay.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		dn := &DelayNode(n.user_data)
		dn.delay.free()
		n.graph.allocator.free(dn)
	})!
	dn.node.config.continuous = true
	return dn
}

pub struct ReverbNode {
	node   &Node
	reverb &Reverb
}

// new_reverb_node returns a new reverb node in graph format.
pub fn (g &NodeGraph) new_reverb_node(cfg ReverbConfig) !&ReverbNode {
	rn := &ReverbNode{
		node:       nil
		reverb:     new_reverb(ReverbConfig{
			...cfg
			channels:    g.channels
			sample_rate: g.sample_rate
			allocator:   g.allocator
		})!
		@allocator: g.allocator
	}
	rn.node = g.effect_node(0, 'reverb', rn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&ReverbNode(n.user_data)).reverb.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		rn := &ReverbNode(n.user_data)
		rn.reverb.free()
		n.graph.allocator.free(rn)
	})!
	rn.node.config.continuous = true
	return rn
}

pub struct ChorusNode {
	node   &Node
	chorus &Chorus
}

// new_chorus_node returns a new chorus node in graph format.
pub fn (g &NodeGraph) new_chorus_node(cfg ChorusConfig) !&ChorusNode {
	cn := &ChorusNode{
		node:       nil
		chorus:     new_chorus(ChorusConfig{
			...cfg
			channels:    g.channels
			sample_rate: g.sample_rate
			allocator:   g.allocator
		})!
		@allocator: g.allocator
	}
	cn.node = g.effect_node(0, 'chorus', cn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&ChorusNode(n.user_data)).chorus.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		cn := &ChorusNode(n.user_data)
		cn.chorus.free()
		n.graph.allocator.free(cn)
	})!
	return cn
}

pub struct PhaserNode {
	node   &Node
	phaser Phaser
}

// new_phaser_node returns a new phaser node in graph format.
pub fn (g &NodeGraph) new_phaser_node(cfg PhaserConfig) !&PhaserNode {
	pn := &PhaserNode{
		node:       nil
		phaser:     make_phaser(PhaserConfig{
			...cfg
			channels:    g.channels
			sample_rate: g.sample_rate
		})!
		@allocator: g.allocator
	}
	pn.node = g.effect_node(0, 'phaser', pn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&PhaserNode(n.user_data)).phaser.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		n.graph.allocator.free(n.user_data)
	})!
	return pn
}

pub struct CompressorNode {
	node       &Node
	compressor Compressor
}

// new_compressor_node returns a new compressor node in graph format.
pub fn (g &NodeGraph) new_compressor_node(cfg CompressorConfig) !&CompressorNode {
	cn := &CompressorNode{
		node:       nil
		compressor: make_compressor(CompressorConfig{
			...cfg
			channels:    g.channels
			sample_rate: g.sample_rate
		})!
		@allocator: g.allocator
	}
	cn.node = g.new_node(
		input_bus_count: 2
		user_data:       cn
		label:           'compressor'
		process:         fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
			cn := &CompressorNode(n.user_data)
			key := if n.has_input(1) { inputs[1] } else { inputs[0] }
			cn.compressor.process_sidechain(outputs[0], inputs[0], key, pcm_frames)
		}
		on_free:         fn(n &Node) {
			n.graph.allocator.free(n.user_data)
		}
	)!
	return cn
}

pub struct DistortionNode {
	node       &Node
	distortion Distortion
}

// new_distortion_node returns a new distortion node of `distortion_type` in graph format.
pub fn (g &NodeGraph) new_distortion_node(distortion_type DistortionType, drive f32) !&DistortionNode {
	dn := &DistortionNode{
		node:       nil
		distortion: Distortion{
			channels:        g.channels
			distortion_type: distortion_type
			drive:           drive
		}
		@allocator: g.allocator
	}
	dn.node = g.effect_node(0, 'distortion', dn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&DistortionNode(n.user_data)).distortion.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		n.graph.allocator.free(n.user_data)
	})!
	return dn
}

pub struct PitchShiftNode {
	node    &Node
	shifter &PitchShifter
}

// new_pitch_shift_node returns a new pitch shift node of `semitones` in graph format.
pub fn (g &NodeGraph) new_pitch_shift_node(semitones f32) !&PitchShiftNode {
	pn := &PitchShiftNode{
		node:       nil
		shifter:    new_pitch_shifter(
			channels:    g.channels
			sample_rate: g.sample_rate
			semitones:   semitones
			allocator:   g.allocator
		)!
		@allocator: g.allocator
	}
	pn.node = g.effect_node(0, 'pitch_shift', pn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&PitchShiftNode(n.user_data)).shifter.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		pn := &PitchShiftNode(n.user_data)
		pn.shifter.free()
		n.graph.allocator.free(pn)
	})!
	return pn
}

pub struct TremoloNode {
	node    &Node
	tremolo Tremolo
}

// new_tremolo_node returns a new tremolo node of `rate_hz` and `depth` in graph format.
pub fn (g &NodeGraph) new_tremolo_node(rate_hz f32, depth f32) !&TremoloNode {
	tn := &TremoloNode{
		node:       nil
		tremolo:    Tremolo{
			channels:    g.channels
			sample_rate: g.sample_rate
			rate_hz:     rate_hz
			depth:       depth
		}
		@allocator: g.allocator
	}
	tn.node = g.effect_node(0, 'tremolo', tn, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		(&TremoloNode(n.user_data)).tremolo.process(outputs[0], inputs[0], pcm_frames)
	}, fn(n &Node) {
		n.graph.allocator.free(n.user_data)
	})!
	return tn
}

pub struct GainPanNode {
	node     &Node
	gainer   Gainer
	panner   Panner
	volume   f32 = f32(1.0)
	is_muted bool
}

// new_gain_pan_node returns a new gain/pan node in graph format.
pub fn (g &NodeGraph) new_gain_pan_node() !&GainPanNode {
	gp := &GainPanNode{
		node:       nil
		gainer:     make_gainer(g.channels, g.sample_rate / 200)
		panner:     Panner{
			channels: g.channels
		}
		@allocator: g.allocator
	}
	gp.node = g.effect_node(0, 'gain_pan', gp, fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
		gp := &GainPanNode(n.user_data)
		gp.gainer.process(outputs[0], inputs[0], pcm_frames)
		gp.panner.process(outputs[0], outputs[0], pcm_frames)
	}, fn(n &Node) {
		n.graph.allocator.free(n.user_data)
	})!
	gp.node.config.metering = true
	return gp
}

// set_volume sets volume to `volume` with a ramp.
pub fn (gp &GainPanNode) set_volume(volume f32) {
	gp.volume = volume
	if !gp.is_muted {
		gp.gainer.set_gain(volume)
	}
}

// set_pan sets pan to a value from -1.0 for left to 1.0 for right.
pub fn (gp &GainPanNode) set_pan(pan f32) {
	gp.panner.pan = pan
}

// set_muted sets `gp` muted or unmuted with a ramp.
pub fn (gp &GainPanNode) set_muted(muted bool) {
	gp.is_muted = muted
	gp.gainer.set_gain(if muted { f32(0.0) } else { gp.volume })
}

pub struct RecorderNode {
	node       &Node
	ring       &RingBuffer
	dropped    i64 // frames lost because `ring` was full
	is_enabled bool = true
}

// new_recorder_node returns a new recorder of `channels` that buffers `capacity` frames.
// Passing `0` as `channels` uses graph channel count.
pub fn (g &NodeGraph) new_recorder_node(channels int, capacity int) !&RecorderNode {
	ch :: g.channels_or(channels)
	rn := &RecorderNode{
		node:       nil
		ring:       new_ring_buffer(capacity, ch, g.allocator)!
		@allocator: g.allocator
	}
	cfg := NodeConfig{
		output_bus_count: 0
		is_sink:          true
		user_data:        rn
		label:            'recorder'
		process:          fn(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
			rn := &RecorderNode(n.user_data)
			if rn.is_enabled {
				written :: rn.ring.write(inputs[0], pcm_frames)
				rn.dropped += i64(pcm_frames - written)
			}
		}
		on_free:          fn(n &Node) {
			rn := &RecorderNode(n.user_data)
			rn.ring.free()
			n.graph.allocator.free(rn)
		}
	}
	cfg.input_channels[0] = ch
	rn.node = g.new_node(cfg) or {
		rn.ring.free()
		g.allocator.free(rn)
		return err
	}
	return rn
}

// flush_to flushes all frames buffered by `rn` to encoder `e` and returns frames encoded.
// NOTE: threads, other than audio thread should call `flush_to` at regular intervals during recording and one more times after recording stops
pub fn (rn &RecorderNode) flush_to(e &Encoder, scratch []f32) !int {
	block :: scratch.len / rn.ring.channels
	done := 0
	for {
		got :: rn.ring.read(scratch.data, block)
		if got == 0 {
			break
		}
		e.write_f32(scratch.data, got)!
		done += got
	}
	return done
}
