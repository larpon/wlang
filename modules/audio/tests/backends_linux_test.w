$import audio
$import time
$import async.atomic

$test {
	backends: c // only the C backend compiles the OS backends
}

struct CallbackCount {
	calls u32
}

fn count_callback(d &audio.Device, output &void, input &void, pcm_frames int) {
	count := &CallbackCount(d.user_data)
	atomic.store_u32(&count.calls, atomic.load_u32(&count.calls) + 1)
}

fn test_linux_backends_enumerate() {
	$if @os.linux {
		for kind in [audio.BackendKind.pulseaudio, .alsa, .jack, .oss] {
			assert audio.is_backend_enabled(kind)
			ctx := audio.new_context(backends: [kind]) or {
				// TODO: library or server is not installed/started ...
				continue
			}
			assert ctx.backend == kind
			for device_type in [audio.DeviceType.playback, .capture] {
				infos :: ctx.devices(device_type, context.temp_allocator)
				assert infos.len > 0
				defaults := 0
				for info in infos {
					assert info.device_type == device_type
					if info.is_default {
						defaults++
					}
				}
				assert defaults >= 1
			}
			ctx.free()
		}
	}
}

fn test_alsa_null_device() {
	$if @os.linux {
		ctx := audio.new_context(backends: [.alsa]) or { return }
		count := CallbackCount{}
		d := ctx.new_device(
			device_type:       .playback
			sample_rate:       44100
			period_pcm_frames: 256
			playback:          audio.DeviceStreamConfig{
				format:    .s16
				channels:  1
				device_id: 'null'
			}
			data_callback:     count_callback
			user_data:         &count
		) or {
			ctx.free()
			return
		}
		assert d.playback.internal_format == .s16
		assert d.playback.internal_channels == 1
		assert d.playback.internal_sample_rate == 44100
		assert d.playback.internal_period_pcm_frames > 0
		d.start() or { panic(err.msg()) }
		time.sleep(20 * time.millisecond)
		d.stop() or { panic(err.msg()) }
		assert atomic.load_u32(&count.calls) > 0
		d.free()
		ctx.free()
	}
}
