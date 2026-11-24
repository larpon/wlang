// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

audio4_libc :: $system_library 'libc'
$c audio4_libc {
	#include <fcntl.h>
	#include <unistd.h>
	#include <sys/ioctl.h>
}

fn audio4_c_open(path &char, flags int) int $foreign audio4_libc 'open'

fn audio4_c_close(fd int) int $foreign audio4_libc 'close'

fn audio4_c_read(fd int, buf &void, count usize) isize $foreign audio4_libc 'read'

fn audio4_c_write(fd int, buf &void, count usize) isize $foreign audio4_libc 'write'

fn audio4_c_ioctl(fd int, request u64, arg &void) int $foreign audio4_libc 'ioctl'

fn audio4_c_access(path &char, mode int) int $foreign audio4_libc 'access'

c_audio4_o_rdonly :: 0 // O_RDONLY
c_audio4_o_wronly :: 1 // O_WRONLY
c_audio4_default_device :: $if @os.netbsd { '/dev/audio' } $else { '/dev/audio0' } // device of an empty `device_id`

// ioctl requests of `sys/audioio.h`
c_audio4_getinfo :: 0x40884115 // AUDIO_GETINFO, NetBSD
c_audio4_setinfo :: 0xc0884116 // AUDIO_SETINFO, NetBSD
c_audio4_getpar :: 0x40404124 // AUDIO_GETPAR, OpenBSD
c_audio4_setpar :: 0xc0404125 // AUDIO_SETPAR, OpenBSD
c_audio4_start :: 0x20004126 // AUDIO_START, OpenBSD
c_audio4_stop :: 0x20004127 // AUDIO_STOP, OpenBSD
c_audio4_flush :: 0x20004118 // AUDIO_FLUSH, NetBSD

c_audio4_encoding_slinear_le :: 6 // AUDIO_ENCODING_SLINEAR_LE, NetBSD
c_audio4_encoding_ulinear_le :: 8 // AUDIO_ENCODING_ULINEAR_LE, NetBSD
c_audio4_mode_play :: 1 // AUMODE_PLAY, NetBSD
c_audio4_mode_record :: 2 // AUMODE_RECORD, NetBSD

// Audio4PrInfo is a C `struct audio_prinfo` of NetBSD.
struct Audio4PrInfo {
	sample_rate u32
	channels    u32
	precision   u32
	encoding    u32
	gain        u32
	port        u32
	seek        u32
	avail_ports u32
	buffer_size u32
	ispare      u32
	samples     u32
	eof         u32
	pause       u8
	error       u8
	waiting     u8
	balance     u8
	cspare      [2]u8
	open        u8
	active      u8
}

// Audio4Info is a C `struct audio_info` of NetBSD.
struct Audio4Info {
	play         Audio4PrInfo
	record       Audio4PrInfo
	monitor_gain u32
	blocksize    u32
	hiwat        u32
	lowat        u32
	ispare1      u32
	mode         u32
}

// Audio4SwPar is a C `struct audio_swpar` of OpenBSD.
struct Audio4SwPar {
	sig   u32
	le    u32
	bits  u32
	bps   u32
	msb   u32
	rate  u32
	pchan u32
	rchan u32
	nblks u32
	round u32
	spare [6]u32
}

// Audio4Device is the state of an audio(4) device.
struct Audio4Device {
	playback_fd int = -1
	capture_fd  int = -1
	is_started  bool
}

// audio4_backend returns vtable of the audio(4) backend of NetBSD and OpenBSD. It uses `/dev/audio` and blocks in reads and writes.
fn audio4_backend() BackendVTable {
	return BackendVTable{
		kind:           .audio4
		name:           'audio4'
		context_init_:  audio4_context_init
		enumerate_:     audio4_enumerate
		device_init_:   audio4_device_init
		device_uninit_: audio4_device_uninit
		device_start_:  audio4_device_start
		write_:         audio4_write
		read_:          audio4_read
	}
}

fn audio4_context_init(ctx &Context) string {
	if audio4_c_access(&char(c_audio4_default_device.str), 0) != 0 {
		return 'no ${c_audio4_default_device}'
	}
	return ''
}

fn audio4_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	out << DeviceInfo{
		id:          c_audio4_default_device
		name:        'Default audio(4) device'
		is_default:  true
		device_type: device_type
	}
	for i in 0..8 {
		path :: '/dev/audio${i}'@(out.allocator)
		if path != c_audio4_default_device && audio4_c_access(&char(path.str), 0) == 0 {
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

fn audio4_device_init(d &Device) string {
	ad := &Audio4Device{
		@allocator: d.context.allocator
	}
	d.backend_data = ad
	if d.device_type.is_playback() {
		msg :: audio4_open_stream(d, &d.playback, d.config.playback, true)
		if msg != '' {
			audio4_device_uninit(d)
			return msg
		}
	}
	if d.device_type.is_capture() {
		msg :: audio4_open_stream(d, &d.capture, d.config.capture, false)
		if msg != '' {
			audio4_device_uninit(d)
			return msg
		}
	}
	return ''
}

// audio4_bits returns the sample size to ask for `format`. Integer formats only.
fn audio4_bits(format Format) int {
	return match format {
		.u8 { 8 }
		.s24 { 24 }
		.s32 { 32 }
		else { 16 }
	}
}

// audio4_open_stream opens and configures the device of one direction.
// audio4_open_stream returns an error message, or, on success, an empty string
fn audio4_open_stream(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_playback bool) string {
	ad := &Audio4Device(d.backend_data)
	cfg :: d.config
	path :: if stream_cfg.device_id != '' {
		stream_cfg.device_id.clone(context.temp_allocator)
	} else {
		c_audio4_default_device
	}
	fd :: audio4_c_open(&char(path.str), if is_playback { c_audio4_o_wronly } else { c_audio4_o_rdonly })
	if fd < 0 {
		return 'can not open `${path}`'@(context.temp_allocator)
	}
	if is_playback {
		ad.playback_fd = fd
	} else {
		ad.capture_fd = fd
	}
	rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
	channels :: if stream_cfg.channels > 0 { stream_cfg.channels } else { c_default_channels }
	periods :: if cfg.periods > 0 { cfg.periods } else { c_default_periods }
	period :: if cfg.period_pcm_frames > 0 {
		if cfg.sample_rate > 0 {
			cfg.period_pcm_frames * rate / cfg.sample_rate
		} else {
			cfg.period_pcm_frames
		}
	} else {
		rate * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	bits :: audio4_bits(stream_cfg.format)
	$if @os.netbsd {
		info := Audio4Info{}
		// AUDIO_INITINFO, all fields `~0` are not changed
		mem.memset(&info, 0xff, isize($sizeof(Audio4Info)))
		pr := if is_playback { &info.play } else { &info.record }
		pr.sample_rate = u32(rate)
		pr.channels = u32(channels)
		pr.precision = u32(bits)
		pr.encoding = u32(if bits == 8 { c_audio4_encoding_ulinear_le } else { c_audio4_encoding_slinear_le })
		info.blocksize = u32(period * pcm_frame_bytes(audio4_format(bits, false), channels))
		info.hiwat = u32(periods)
		info.mode = u32(if is_playback { c_audio4_mode_play } else { c_audio4_mode_record })
		if audio4_c_ioctl(fd, u64(c_audio4_setinfo), &info) < 0 {
			return 'AUDIO_SETINFO failed'
		}
		if audio4_c_ioctl(fd, u64(c_audio4_getinfo), &info) < 0 {
			return 'AUDIO_GETINFO failed'
		}
		pr_actual :: if is_playback { &info.play } else { &info.record }
		is_unsigned :: pr_actual.encoding == u32(c_audio4_encoding_ulinear_le) || pr_actual.encoding == 11
		format :: audio4_format(int(pr_actual.precision), is_unsigned)
		if format == .unknown || (pr_actual.encoding != u32(c_audio4_encoding_slinear_le) && !is_unsigned) {
			return 'the device has no supported sample format'
		}
		s.internal_format = format
		s.internal_channels = int(pr_actual.channels)
		s.internal_sample_rate = int(pr_actual.sample_rate)
		pcm_frame_size :: pcm_frame_bytes(format, s.internal_channels)
		s.internal_period_pcm_frames = if info.blocksize > 0 && pcm_frame_size > 0 {
			int(info.blocksize) / pcm_frame_size
		} else {
			period
		}
		s.internal_periods = if info.hiwat > 0 { int(info.hiwat) } else { periods }
	} $else {
		par := Audio4SwPar{}
		// AUDIO_INITPAR, all fields `~0` are not changed
		mem.memset(&par, 0xff, isize($sizeof(Audio4SwPar)))
		par.sig = u32(if bits == 8 { 0 } else { 1 })
		par.le = 1
		par.bits = u32(bits)
		par.bps = u32(if bits == 24 { 3 } else { bits / 8 })
		par.msb = 1
		par.rate = u32(rate)
		if is_playback {
			par.pchan = u32(channels)
		} else {
			par.rchan = u32(channels)
		}
		par.round = u32(period)
		par.nblks = u32(periods)
		if audio4_c_ioctl(fd, u64(c_audio4_setpar), &par) < 0 {
			return 'AUDIO_SETPAR failed'
		}
		if audio4_c_ioctl(fd, u64(c_audio4_getpar), &par) < 0 {
			return 'AUDIO_GETPAR failed'
		}
		// `msb` samples of fewer `bits` than `bps` bytes are read and written as samples of `bps` bytes
		format :: if par.le == 1 && (int(par.bps) * 8 == int(par.bits) || par.msb == 1) {
			audio4_format(int(par.bps) * 8, par.sig == 0)
		} else {
			Format.unknown
		}
		if format == .unknown {
			return 'the device has no supported sample format'
		}
		s.internal_format = format
		s.internal_channels = int(if is_playback { par.pchan } else { par.rchan })
		s.internal_sample_rate = int(par.rate)
		s.internal_period_pcm_frames = if par.round > 0 { int(par.round) } else { period }
		s.internal_periods = if par.nblks > 0 { int(par.nblks) } else { periods }
	}
	s.name = if stream_cfg.device_id != '' { stream_cfg.device_id } else { c_audio4_default_device }
	return ''
}

// audio4_format returns the format of `bits` bit samples, or `.unknown` if there is none.
fn audio4_format(bits int, is_unsigned bool) Format {
	if is_unsigned {
		return if bits == 8 { .u8 } else { .unknown }
	}
	return match bits {
		16 { .s16 }
		24 { .s24 }
		32 { .s32 }
		else { .unknown }
	}
}

fn audio4_device_uninit(d &Device) {
	ad := &Audio4Device(d.backend_data)
	for fd in [2]int{ad.playback_fd, ad.capture_fd} {
		if fd >= 0 {
			audio4_c_close(fd)
		}
	}
	d.context.allocator.free(ad)
	d.backend_data = nil
}

// audio4_device_start starts the devices. OpenBSD needs `AUDIO_START`.
// Blocking reads and writes return within period, so stop does not need a backend fn. The next start then stops or flushes the devices.
fn audio4_device_start(d &Device) string {
	ad := &Audio4Device(d.backend_data)
	for fd in [2]int{ad.playback_fd, ad.capture_fd} {
		if fd < 0 {
			continue
		}
		$if @os.netbsd {
			if ad.is_started {
				audio4_c_ioctl(fd, u64(c_audio4_flush), nil)
			}
		} $else {
			if ad.is_started {
				audio4_c_ioctl(fd, u64(c_audio4_stop), nil)
			}
			if audio4_c_ioctl(fd, u64(c_audio4_start), nil) < 0 {
				return 'AUDIO_START failed'
			}
		}
	}
	ad.is_started = true
	return ''
}

// audio4_transfer writes or reads `bytes` bytes and returns `0`, or `-1` on error.
fn audio4_transfer(fd int, buffer &void, bytes int, is_playback bool) int {
	done := 0
	for done < bytes {
		ptr :: &u8(buffer) + isize(done)
		n :: if is_playback {
			audio4_c_write(fd, ptr, usize(bytes - done))
		} else {
			audio4_c_read(fd, ptr, usize(bytes - done))
		}
		if n <= 0 {
			return -1
		}
		done += int(n)
	}
	return 0
}

fn audio4_write(d &Device, src &void, pcm_frames int) int {
	s :: &d.playback
	if audio4_transfer((&Audio4Device(d.backend_data)).playback_fd, src, pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels), true) < 0 {
		return -1
	}
	return pcm_frames
}

fn audio4_read(d &Device, dst &void, pcm_frames int) int {
	s :: &d.capture
	if audio4_transfer((&Audio4Device(d.backend_data)).capture_fd, dst, pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels), false) < 0 {
		return -1
	}
	return pcm_frames
}
