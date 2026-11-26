// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `w_audio_*` fns are imports of the WASI module that `modules/audio/web/audio_worker.js` adds to the
// `wasi_snapshot_preview1` imports.
// NOTE: current, plain, WASI runtime does not have these

libwebaudio :: $system_library 'wasi_snapshot_preview1'

fn w_audio_open(is_capture int, channels int, sample_rate int, period_pcm_frames int, periods int, info &int) int $foreign libwebaudio
fn w_audio_start(id int) int $foreign libwebaudio
fn w_audio_stop(id int) int $foreign libwebaudio
fn w_audio_close(id int) $foreign libwebaudio
fn w_audio_write(id int, src &void, pcm_frames int) int $foreign libwebaudio
fn w_audio_read(id int, dst &void, pcm_frames int) int $foreign libwebaudio
fn w_audio_event(id int) int $foreign libwebaudio

c_webaudio_event_unlocked :: 1 // `unlocked` event of `w_audio_event`
c_webaudio_event_error :: 2 // `error` event of `w_audio_event`

// WebAudioDevice is the state of a WASI Web Audio device.
// `*_id` are JavaScript stream ids.
struct WebAudioDevice {
	playback_id int
	capture_id  int
}

// webaudio_backend returns vtable of the Web Audio backend for WASI modules. (See JavaScript in `modules/audio/web/`).
// It works by writing and readings periods in ring buffers of an `AudioWorklet`.
// Workers are blocked and the module has no device thread so everyhting run via `Device.pump`.
fn webaudio_backend() BackendVTable {
	return BackendVTable{
		kind:           .webaudio
		name:           'webaudio'
		poll_:          webaudio_poll
		device_init_:   fn(d &Device) string {
			cfg :: d.config
			if d.device_type == .loopback {
				return 'loopback devices are not supported'
			}
			if (d.device_type.is_playback() && cfg.playback.share_mode == .exclusive)
				|| (d.device_type.is_capture() && cfg.capture.share_mode == .exclusive) {
				return 'exclusive mode is not supported'
			}
			wa := &WebAudioDevice{
				@allocator: d.context.allocator
			}
			if d.device_type.is_capture() {
				wa.capture_id = webaudio_open(d, &d.capture, cfg.capture, true) or {
					d.context.allocator.free(wa)
					return err.msg()
				}
			}
			if d.device_type.is_playback() {
				wa.playback_id = webaudio_open(d, &d.playback, cfg.playback, false) or {
					if wa.capture_id > 0 {
						w_audio_close(wa.capture_id)
					}
					d.context.allocator.free(wa)
					return err.msg()
				}
			}
			d.backend_data = wa
			return ''
		}
		device_uninit_: fn(d &Device) {
			wa := &WebAudioDevice(d.backend_data)
			if wa.playback_id > 0 {
				w_audio_close(wa.playback_id)
			}
			if wa.capture_id > 0 {
				w_audio_close(wa.capture_id)
			}
			d.context.allocator.free(wa)
		}
		device_start_:  fn(d &Device) string {
			wa := &WebAudioDevice(d.backend_data)
			if wa.capture_id > 0 && w_audio_start(wa.capture_id) != 0 {
				return 'starting the capture stream failed'
			}
			if wa.playback_id > 0 && w_audio_start(wa.playback_id) != 0 {
				if wa.capture_id > 0 {
					w_audio_stop(wa.capture_id)
				}
				return 'starting the playback stream failed'
			}
			return ''
		}
		device_stop_:   fn(d &Device) string {
			wa := &WebAudioDevice(d.backend_data)
			if wa.playback_id > 0 {
				w_audio_stop(wa.playback_id)
			}
			if wa.capture_id > 0 {
				w_audio_stop(wa.capture_id)
			}
			return ''
		}
		write_:         fn(d &Device, src &void, pcm_frames int) int {
			return w_audio_write((&WebAudioDevice(d.backend_data)).playback_id, src, pcm_frames)
		}
		read_:          fn(d &Device, dst &void, pcm_frames int) int {
			return w_audio_read((&WebAudioDevice(d.backend_data)).capture_id, dst, pcm_frames)
		}
	}
}

// webaudio_open opens the JavaScript stream of one direction and sets the internal format of `s` then return the stream id.
fn webaudio_open(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_capture bool) !int {
	cfg :: d.config
	rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
	period_pcm_frames :: if cfg.period_pcm_frames > 0 {
		cfg.period_pcm_frames
	} else {
		rate * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	channels :: if stream_cfg.channels > 0 {
		stream_cfg.channels
	} else if is_capture {
		1
	} else {
		c_default_channels
	}
	info := [4]int{} // channels, sample rate, period frames and periods of the stream
	id :: w_audio_open(if is_capture { 1 } else { 0 }, channels, cfg.sample_rate, period_pcm_frames, cfg.periods, &info[0])
	if id <= 0 {
		return error(if is_capture {
			'opening the Web Audio capture stream failed'
		} else {
			'opening the Web Audio playback stream failed'
		})
	}
	s.internal_format = .f32
	s.internal_channels = info[0]
	s.internal_sample_rate = info[1]
	s.internal_period_pcm_frames = info[2]
	s.internal_periods = info[3]
	s.name = if is_capture { 'Web Audio microphone' } else { 'Web Audio output' }
	return id
}

fn webaudio_poll(d &Device) {
	wa := &WebAudioDevice(d.backend_data)
	for id in [2]int{wa.playback_id, wa.capture_id} {
		if id > 0 {
			webaudio_notify(d, w_audio_event(id))
		}
	}
}

fn webaudio_notify(d &Device, event int) {
	match event {
		c_webaudio_event_unlocked { d.notify(.unlocked) }
		c_webaudio_event_error { d.notify(.error) }
		else {}
	}
}
