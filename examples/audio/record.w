// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Records via default capture device to an output file.
// Use file extension (`.wav`, `.flac`, `.mp3` or `.ogg`) in <file> below to control the output format.
//
// Usage: wlang -b c run examples/audio/record.w <file> [seconds]
$import audio
$import strconv
$import time

struct Recording {
	ring &audio.RingBuffer
}

// on_capture runs on audio thread.
fn on_capture(d &audio.Device, output &void, input &void, pcm_frames int) {
	(&Recording(d.user_data)).ring.write(&f32(input), pcm_frames)
}

fn main() {
	args := arguments(context.@allocator)
	if args.len < 2 {
		println('usage: record <file> [seconds]')
		return
	}
	seconds :: if args.len > 2 { strconv.atof64(args[2]) or { 5.0 } } else { 5.0 }
	rec := Recording{
		ring: nil
	}
	d := audio.new_device(
		device_type:   .capture
		capture:       audio.DeviceStreamConfig{
			format: .f32
		}
		data_callback: on_capture
		user_data:     &rec
	) or {
		eprintln(err.msg())
		return
	}
	fmt :: d.capture_format()
	rec.ring = audio.new_ring_buffer(fmt.sample_rate * 2, fmt.channels) or { panic(err.msg()) }
	e := audio.new_encoder_to_file(args[1], encoding: .unknown, channels: fmt.channels, sample_rate: fmt.sample_rate) or {
		panic(err.msg())
	}
	scratch := []f32{len: 4096 * fmt.channels}
	println('recording ${seconds:.1} s of ${fmt.channels} channels at ${fmt.sample_rate} Hz with ${d.context.backend_name()}')
	d.start() or { panic(err.msg()) }
	watch := time.new_stopwatch()
	watch.start()
	// encode frames on main thread (do not *encode* in audio thread :D)
	for watch.elapsed().seconds() < seconds {
		d.pump(20 * time.millisecond)
		for {
			got :: rec.ring.read(scratch.data, 4096)
			if got == 0 {
				break
			}
			e.write_f32(scratch.data, got) or { panic(err.msg()) }
		}
	}
	d.stop() or {}
	e.finish() or { panic(err.msg()) }
	println('wrote ${e.pcm_frames_written()} frames to ${args[1]}')
	e.free()
	d.free()
	rec.ring.free()
	scratch.free()
}
