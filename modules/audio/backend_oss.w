// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

oss_libc :: $system_library 'libc'
$c oss_libc {
	#include <fcntl.h>
	#include <unistd.h>
	#include <sys/ioctl.h>
}

fn oss_c_open(path &char, flags int) int $foreign oss_libc 'open'

fn oss_c_close(fd int) int $foreign oss_libc 'close'

fn oss_c_read(fd int, buf &void, count usize) isize $foreign oss_libc 'read'

fn oss_c_write(fd int, buf &void, count usize) isize $foreign oss_libc 'write'

fn oss_c_ioctl(fd int, request u64, arg &void) int $foreign oss_libc 'ioctl'

fn oss_c_access(path &char, mode int) int $foreign oss_libc 'access'

c_oss_o_rdonly :: 0 // O_RDONLY
c_oss_o_wronly :: 1 // O_WRONLY
c_oss_default_device :: '/dev/dsp' // empty `device_id`

// ioctl requests of `sys/soundcard.h`. FreeBSD swaps the read and write bits of Linux and has `IOC_VOID`.
c_oss_dsp_reset :: $if @os.freebsd { 0x20005000 } $else { 0x5000 }
c_oss_dsp_speed :: 0xc0045002
c_oss_dsp_setfmt :: 0xc0045005
c_oss_dsp_channels :: 0xc0045006
c_oss_dsp_setfragment :: 0xc004500a
c_oss_dsp_getospace :: $if @os.freebsd { 0x4010500c } $else { 0x8010500c }
c_oss_dsp_getispace :: $if @os.freebsd { 0x4010500d } $else { 0x8010500d }

// OSSBufferInfo is a C `audio_buf_info`.
struct OSSBufferInfo {
	fragments  int
	fragstotal int
	fragsize   int
	bytes      int
}

// OSSDevice is the state of an OSS device.
struct OSSDevice {
	playback_fd int = -1
	capture_fd  int = -1
}

// oss_backend returns vtable of the OSS backend.
fn oss_backend() BackendVTable {
	return BackendVTable{
		kind:           .oss
		name:           'oss'
		context_init_:  oss_context_init
		enumerate_:     oss_enumerate
		device_init_:   oss_device_init
		device_uninit_: oss_device_uninit
		device_stop_:   oss_device_stop
		write_:         oss_write
		read_:          oss_read
	}
}

fn oss_context_init(ctx &Context) string {
	if oss_c_access(&char(c_oss_default_device.str), 0) != 0 {
		return 'no /dev/dsp'
	}
	return ''
}

fn oss_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	out << DeviceInfo{
		id:          c_oss_default_device
		name:        'Default OSS device'
		is_default:  true
		device_type: device_type
	}
	for i in 0..8 {
		path :: '/dev/dsp${i}'@(out.allocator)
		if oss_c_access(&char(path.str), 0) == 0 {
			out << DeviceInfo{
				id:          path
				name:        path
				device_type: device_type
			}
		} else {
			out.allocator.free(path.str)
		}
	}
}

// oss_format returns `AFMT_*` of `format`.
// NOTE: devices can in some cases replace it with formats known to the device...
fn oss_format(format Format) int {
	return match format {
		.u8 { 0x08 } // AFMT_U8
		.s32 { 0x1000 } // AFMT_S32_LE
		else { 0x10 } // AFMT_S16_LE
	}
}

fn oss_device_init(d &Device) string {
	od := &OSSDevice{
		@allocator: d.context.allocator
	}
	d.backend_data = od
	if d.device_type.is_playback() {
		msg :: oss_open_stream(d, &d.playback, d.config.playback, true)
		if msg != '' {
			oss_device_uninit(d)
			return msg
		}
	}
	if d.device_type.is_capture() {
		msg :: oss_open_stream(d, &d.capture, d.config.capture, false)
		if msg != '' {
			oss_device_uninit(d)
			return msg
		}
	}
	return ''
}

// oss_open_stream opens and configures the device of one direction.
// oss_open_stream returns an error message, or an empty string on success.
fn oss_open_stream(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_playback bool) string {
	od := &OSSDevice(d.backend_data)
	cfg :: d.config
	path :: if stream_cfg.device_id != '' {
		stream_cfg.device_id.clone(context.temp_allocator)
	} else {
		c_oss_default_device
	}
	fd :: oss_c_open(&char(path.str), if is_playback { c_oss_o_wronly } else { c_oss_o_rdonly })
	if fd < 0 {
		return 'can not open `${path}`'@(context.temp_allocator)
	}
	if is_playback {
		od.playback_fd = fd
	} else {
		od.capture_fd = fd
	}
	// the fragment size is set before the format
	periods :: if cfg.periods > 0 { cfg.periods } else { c_default_periods }
	want_rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
	want_channels :: if stream_cfg.channels > 0 { stream_cfg.channels } else { c_default_channels }
	period_bytes :: oss_period_pcm_frames(cfg, want_rate) * pcm_frame_bytes(.s16, want_channels)
	fragment_shift := 4
	for (1 << (fragment_shift + 1)) <= period_bytes && fragment_shift < 16 {
		fragment_shift++
	}
	fragment := (periods << 16) | fragment_shift
	oss_c_ioctl(fd, u64(c_oss_dsp_setfragment), &fragment)
	afmt := oss_format(stream_cfg.format)
	if oss_c_ioctl(fd, u64(c_oss_dsp_setfmt), &afmt) < 0 {
		return 'SNDCTL_DSP_SETFMT failed'
	}
	format :: match afmt {
		0x08 { Format.u8 }
		0x10 { .s16 }
		0x1000 { .s32 }
		else { .unknown }
	}
	if format == .unknown {
		return 'the device has no supported sample format'
	}
	channels := want_channels
	if oss_c_ioctl(fd, u64(c_oss_dsp_channels), &channels) < 0 || channels < 1 {
		return 'SNDCTL_DSP_CHANNELS failed'
	}
	rate := want_rate
	if oss_c_ioctl(fd, u64(c_oss_dsp_speed), &rate) < 0 || rate < 1 {
		return 'SNDCTL_DSP_SPEED failed'
	}
	pcm_frame_size :: pcm_frame_bytes(format, channels)
	space := OSSBufferInfo{}
	period := oss_period_pcm_frames(cfg, rate)
	actual_periods := periods
	if oss_c_ioctl(fd, u64(if is_playback { c_oss_dsp_getospace } else { c_oss_dsp_getispace }), &space) == 0
		&& space.fragsize >= pcm_frame_size {
		period = space.fragsize / pcm_frame_size
		actual_periods = space.fragstotal
	}
	s.internal_format = format
	s.internal_channels = channels
	s.internal_sample_rate = rate
	s.internal_period_pcm_frames = if period > 0 { period } else { 1 }
	s.internal_periods = if actual_periods > 0 { actual_periods } else { periods }
	s.name = if stream_cfg.device_id != '' { stream_cfg.device_id } else { c_oss_default_device }
	return ''
}

fn oss_period_pcm_frames(cfg DeviceConfig, rate int) int {
	if cfg.period_pcm_frames > 0 {
		return if cfg.sample_rate > 0 { cfg.period_pcm_frames * rate / cfg.sample_rate } else { cfg.period_pcm_frames }
	}
	ms :: if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }
	return rate * ms / 1000
}

fn oss_device_uninit(d &Device) {
	od := &OSSDevice(d.backend_data)
	for fd in [2]int{od.playback_fd, od.capture_fd} {
		if fd >= 0 {
			oss_c_close(fd)
		}
	}
	d.context.allocator.free(od)
	d.backend_data = nil
}

// oss_device_stop discards buffered frames. A blocked read or write then returns.
fn oss_device_stop(d &Device) string {
	od :: &OSSDevice(d.backend_data)
	for fd in [2]int{od.playback_fd, od.capture_fd} {
		if fd >= 0 {
			oss_c_ioctl(fd, u64(c_oss_dsp_reset), nil)
		}
	}
	return ''
}

// oss_transfer writes or reads `bytes` bytes and returns `0`, or `-1` on error.
fn oss_transfer(fd int, buffer &void, bytes int, is_playback bool) int {
	done := 0
	for done < bytes {
		ptr :: &u8(buffer) + isize(done)
		n :: if is_playback {
			oss_c_write(fd, ptr, usize(bytes - done))
		} else {
			oss_c_read(fd, ptr, usize(bytes - done))
		}
		if n <= 0 {
			return -1
		}
		done += int(n)
	}
	return 0
}

fn oss_write(d &Device, src &void, pcm_frames int) int {
	s :: &d.playback
	if oss_transfer((&OSSDevice(d.backend_data)).playback_fd, src, pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels), true) < 0 {
		return -1
	}
	return pcm_frames
}

fn oss_read(d &Device, dst &void, pcm_frames int) int {
	s :: &d.capture
	if oss_transfer((&OSSDevice(d.backend_data)).capture_fd, dst, pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels), false) < 0 {
		return -1
	}
	return pcm_frames
}
