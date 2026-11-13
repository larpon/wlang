$test {
	backends: c
}

$import audio
$import time

struct Counter {
	pcm_frames int
}

fn count_pcm_frames(d &audio.Device, output &void, input &void, pcm_frames int) {
	(&Counter(d.user_data)).pcm_frames += pcm_frames
}

fn test_null_device_thread_runs_in_real_time() {
	counter := Counter{}
	ctx := audio.new_context(backends: [audio.BackendKind.null]) or { panic(err.msg()) }
	nd := ctx.new_device(
		sample_rate:       48000
		period_pcm_frames: 480
		data_callback:     count_pcm_frames
		user_data:         &counter
	) or { panic(err.msg()) }
	nd.start() or { panic(err.msg()) }
	time.sleep(200 * time.millisecond)
	nd.stop() or { panic(err.msg()) }
	// 200 ms are 9600 frames, and the range allows for scheduling jitter
	assert counter.pcm_frames >= 4800 && counter.pcm_frames <= 14400, '${counter.pcm_frames} frames'
	nd.free()
	ctx.free()
}

fn test_engine_on_null_device_with_job_thread() {
	ctx := audio.new_context(backends: [audio.BackendKind.null]) or { panic(err.msg()) }
	e := audio.new_engine(context: ctx, sample_rate: 48000, channels: 2) or { panic(err.msg()) }
	assert e.get_resource_manager().is_threaded()
	w := audio.make_waveform(channels: 1, sample_rate: 48000) or { panic(err.msg()) }
	ds := w.data_source()
	s := e.new_sound_from_data_source(&ds) or { panic(err.msg()) }
	s.start()
	time.sleep(100 * time.millisecond)
	assert s.is_playing() && s.get_time() > i64(0)
	s.stop()
	s.free()
	e.free()
	ctx.free()
}
