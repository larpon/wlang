// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

@[params]
pub struct DataConverterConfig {
	format_in       Format = .f32
	format_out      Format = .f32
	channels_in     int = 2
	channels_out    int = 2
	sample_rate_in  int = c_default_sample_rate
	sample_rate_out int = c_default_sample_rate
	channel_map_in  ChannelMap // the default map of `channels_in` if empty
	channel_map_out ChannelMap // the default map of `channels_out` if empty
	mix_mode        ChannelMixMode = .rectangular
	dither          DitherMode = .none
	algorithm       ResampleAlgorithm = .linear
	allocator       mem.Allocator
}

// DataConverter converts PCM frames between formats, channel maps and sample rates.
pub struct DataConverter {
	config        DataConverterConfig
	channels      ChannelConverter
	resampler     &Resampler
	has_resampler bool
	rng           LCG
	in_buffer     []f32 // input as `f32`
	mid_buffer    []f32 // after first stage
	out_buffer    []f32 // after both stages
}

// new_data_converter returns a new heap allocated converter.
pub fn new_data_converter(cfg DataConverterConfig) !&DataConverter {
	if cfg.format_in == .unknown || cfg.format_out == .unknown {
		return error('audio: unknown sample format')
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	map_in :: if cfg.channel_map_in.channels == 0 { default_channel_map(cfg.channels_in) } else { cfg.channel_map_in }
	map_out :: if cfg.channel_map_out.channels == 0 {
		default_channel_map(cfg.channels_out)
	} else {
		cfg.channel_map_out
	}
	channels :: make_channel_converter(map_in: map_in, map_out: map_out, mix_mode: cfg.mix_mode)!
	block :: c_block_pcm_frames * c_max_channels
	dc := &DataConverter{
		config:     DataConverterConfig{
			...cfg
			channel_map_in:  map_in
			channel_map_out: map_out
			allocator:       alloc
		}
		channels:   channels
		resampler:  nil
		in_buffer:  []f32{len: block, @allocator: alloc}
		mid_buffer: []f32{len: block, @allocator: alloc}
		out_buffer: []f32{len: block, @allocator: alloc}
		@allocator: alloc
	}
	if cfg.sample_rate_in != cfg.sample_rate_out {
		// resample at lower channel count
		dc.resampler = new_resampler(
			channels:        if cfg.channels_in < cfg.channels_out { cfg.channels_in } else { cfg.channels_out }
			sample_rate_in:  cfg.sample_rate_in
			sample_rate_out: cfg.sample_rate_out
			algorithm:       cfg.algorithm
			allocator:       alloc
		) or {
			dc.free()
			return err
		}
		dc.has_resampler = true
	}
	return dc
}

// free frees `dc`.
pub fn (dc &DataConverter) free() {
	alloc :: dc.config.allocator
	if dc.has_resampler {
		dc.resampler.free()
	}
	dc.in_buffer.free()
	dc.mid_buffer.free()
	dc.out_buffer.free()
	alloc.free(dc)
}

// is_passthrough returns `true` if `dc` copies frames unchanged.
pub fn (dc &DataConverter) is_passthrough() bool {
	return !dc.has_resampler && dc.config.format_in == dc.config.format_out && dc.channels.path == .passthrough
}

// set_rate sets sample rates. It returns an error if `dc` was made with equal rates.
pub fn (dc &DataConverter) set_rate(sample_rate_in int, sample_rate_out int) ! {
	if !dc.has_resampler {
		return error('audio: the converter was made without a resampler')
	}
	dc.resampler.set_rate(sample_rate_in, sample_rate_out)!
}

// required_input_pcm_frames returns input frames needed to produce `pcm_frames_out` frames.
pub fn (dc &DataConverter) required_input_pcm_frames(pcm_frames_out int) int {
	return if dc.has_resampler { dc.resampler.required_input_pcm_frames(pcm_frames_out) } else { pcm_frames_out }
}

// expected_output_pcm_frames returns frames produced from `pcm_frames_in` input frames.
pub fn (dc &DataConverter) expected_output_pcm_frames(pcm_frames_in int) int {
	return if dc.has_resampler { dc.resampler.expected_output_pcm_frames(pcm_frames_in) } else { pcm_frames_in }
}

// process processes up to `src_pcm_frames` frames at `src`. PCM frames are converted up to `dst_pcm_frames` at `dst`.
pub fn (dc &DataConverter) process(src &void, src_pcm_frames int, dst &void, dst_pcm_frames int) ProcessResult {
	cfg :: dc.config
	in_bytes :: pcm_frame_bytes(cfg.format_in, cfg.channels_in)
	out_bytes :: pcm_frame_bytes(cfg.format_out, cfg.channels_out)
	if dc.is_passthrough() {
		count :: if src_pcm_frames < dst_pcm_frames { src_pcm_frames } else { dst_pcm_frames }
		mem.memmove(dst, src, isize(count * in_bytes))
		return ProcessResult{
			pcm_frames_in:  count
			pcm_frames_out: count
		}
	}
	consumed := 0
	produced := 0
	for produced < dst_pcm_frames {
		want_out := dst_pcm_frames - produced
		if want_out > c_block_pcm_frames {
			want_out = c_block_pcm_frames
		}
		chunk_in := src_pcm_frames - consumed
		if chunk_in > c_block_pcm_frames {
			chunk_in = c_block_pcm_frames
		}
		if !dc.has_resampler {
			if chunk_in > want_out {
				chunk_in = want_out
			}
			if chunk_in == 0 {
				break
			}
		}
		pcm_to_f32(dc.in_buffer.data, &u8(src) + isize(consumed * in_bytes), cfg.format_in, i64(chunk_in * cfg.channels_in))
		result := ProcessResult{
			pcm_frames_in:  chunk_in
			pcm_frames_out: chunk_in
		}
		if !dc.has_resampler {
			dc.channels.process(dc.out_buffer.data, dc.in_buffer.data, chunk_in)
		} else if cfg.channels_in <= cfg.channels_out {
			result = dc.resampler.process(dc.in_buffer.data, chunk_in, dc.mid_buffer.data, want_out)
			dc.channels.process(dc.out_buffer.data, dc.mid_buffer.data, result.pcm_frames_out)
		} else {
			dc.channels.process(dc.mid_buffer.data, dc.in_buffer.data, chunk_in)
			result = dc.resampler.process(dc.mid_buffer.data, chunk_in, dc.out_buffer.data, want_out)
		}
		to :: &u8(dst) + isize(produced * out_bytes)
		count :: i64(result.pcm_frames_out * cfg.channels_out)
		f32_to_pcm(to, cfg.format_out, dc.out_buffer.data, count, cfg.dither, &dc.rng)
		consumed += result.pcm_frames_in
		produced += result.pcm_frames_out
		if result.pcm_frames_in == 0 && result.pcm_frames_out == 0 {
			break
		}
	}
	return ProcessResult{
		pcm_frames_in:  consumed
		pcm_frames_out: produced
	}
}
