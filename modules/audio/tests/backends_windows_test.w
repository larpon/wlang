$import audio
$import time
$import async.atomic

$test {
	backends: c // only the C backend compiles the OS backends
}

struct WindowsCallbackCount {
	calls u32
}

fn windows_count_callback(d &audio.Device, output &void, input &void, pcm_frames int) {
	count := &WindowsCallbackCount(d.user_data)
	atomic.store_u32(&count.calls, atomic.load_u32(&count.calls) + 1)
}

fn test_windows_backends_enumerate() {
	for kind in [audio.BackendKind.wasapi, .dsound, .winmm] {
		$if @os.windows {
			assert audio.is_backend_enabled(kind)
			ctx := audio.new_context(backends: [kind]) or {
				// TODO: no audio service...
				continue
			}
			assert ctx.backend == kind
			for device_type in [audio.DeviceType.playback, .capture] {
				infos :: ctx.devices(device_type, context.temp_allocator)
				for info in infos {
					assert info.device_type == device_type
					assert info.name != ''
				}
			}
			ctx.free()
		} $else {
			assert !audio.is_backend_enabled(kind)
		}
	}
}

fn test_windows_backends_play() {
	$if @os.windows {
		for kind in [audio.BackendKind.wasapi, .dsound, .winmm] {
			ctx := audio.new_context(backends: [kind]) or { continue }
			count := WindowsCallbackCount{}
			d := ctx.new_device(
				device_type:   .playback
				sample_rate:   44100
				playback:      audio.DeviceStreamConfig{
					format:   .s16
					channels: 1
				}
				data_callback: windows_count_callback
				user_data:     &count
			) or {
				// TODO: no playback device...
				ctx.free()
				continue
			}
			assert d.playback.internal_channels > 0
			assert d.playback.internal_sample_rate > 0
			assert d.playback.internal_period_pcm_frames > 0
			d.start() or { panic(err.msg()) }
			time.sleep(100 * time.millisecond)
			d.stop() or { panic(err.msg()) }
			assert atomic.load_u32(&count.calls) > 0
			d.free()
			ctx.free()
		}
	}
}
