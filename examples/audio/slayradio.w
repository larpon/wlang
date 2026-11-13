// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Plays the 128 kbps MP3 stream of the excellent C64 remix radio SLAY Radio (https://www.slayradio.org)
//
// Playing titles are extracted and printed from ICY metadata of the stream.
//
// Usage: wlang -b c run examples/audio/slayradio.w play [seconds]

$import audio
$import audio.mp3
$import encoding.utf8
$import io
$import net
$import time

c_relays :: [2]string{
	// relays found in https://www.slayradio.org/tune_in.php/128kbps/slayradio.128.m3u
	'relay4.slayradio.org', 'relay1.slayradio.org',
}
c_port :: u16(8000)
c_wait_for_data_ms :: 10000
c_buffer_seconds :: 2
c_history_bytes :: 65536 // MP3 bytes buffered for seeking in the decoder, here mostly for example reasons

struct HTTPStream {
	socket     net.TcpSocket
	metaint    int // MP3 bytes between two metadata blocks, or `0`
	until_meta int // MP3 bytes until the next metadata block
	scratch    []u8
	history    []u8 // ring of the last MP3 bytes
	received   i64 // MP3 bytes received
	position   i64 // position of decoder
	title      string
	device     &audio.Device
}

// receive receives up to `n` bytes into `dst`.
fn (stream &HTTPStream) receive(dst &u8, n int) int {
	view := stream.scratch.slice_view(0, if n < stream.scratch.len { n } else { stream.scratch.len })
	waited := time.new_stopwatch()
	for {
		got := stream.socket.read(view) or { return 0 }
		if got > 0 {
			for index in 0..got {
				dst[index] = view[index]
			}
			return got
		}
		if waited.elapsed().milliseconds() > c_wait_for_data_ms {
			return 0
		}
		if stream.device != nil {
			stream.device.pump(5 * time.millisecond)
		} else {
			time.sleep(5 * time.millisecond)
		}
	}
	return 0
}

// receive_exactly receives exactly `n` bytes into `dst`.
// receive_exactly returns `false` if the stream ends before `n` bytes has been received.
fn (stream &HTTPStream) receive_exactly(dst &u8, n int) bool {
	done := 0
	for done < n {
		got :: stream.receive(dst + isize(done), n - done)
		if got == 0 {
			return false
		}
		done += got
	}
	return true
}

fn fix_double_utf8(text string) string {
	bytes := []u8{@allocator: context.temp_allocator}
	index := 0
	for index < int(text.len) {
		lead :: text[index]
		if lead < 0x80 {
			bytes << lead
			index++
		} else if (lead == 0xC2 || lead == 0xC3) && index + 1 < int(text.len) && text[index + 1] & 0xC0 == 0x80 {
			decoded :: ((lead & 0x1F) << 6) | (text[index + 1] & 0x3F)
			bytes << decoded
			index += 2
		} else {
			return text
		}
	}
	return if utf8.validate(bytes.data, bytes.len) { bytes.bytestr() } else { text }
}

fn (stream &HTTPStream) read_metadata() bool {
	length := u8(0)
	if !stream.receive_exactly(&length, 1) {
		return false
	}
	if length == 0 {
		return true
	}
	block := []u8{len: int(length) * 16, @allocator: context.temp_allocator}
	if !stream.receive_exactly(block.data, block.len) {
		return false
	}
	text :: block.bytestr()
	title :: fix_double_utf8(text.all_after("StreamTitle='", context.temp_allocator).all_before("';", context.temp_allocator))
	if title.len > 0 && title != stream.title {
		stream.title = title.clone(context.@allocator)
		println('now playing: ${stream.title}')
	}
	return true
}

// fetch fetches up to `n` MP3 bytes into `dst`.
fn (stream &HTTPStream) fetch(dst &u8, n int) int {
	if stream.metaint > 0 && stream.until_meta == 0 {
		if !stream.read_metadata() {
			return 0
		}
		stream.until_meta = stream.metaint
	}
	want := n
	if stream.metaint > 0 && want > stream.until_meta {
		want = stream.until_meta
	}
	got :: stream.receive(dst, want)
	stream.until_meta -= got
	for index in 0..got {
		stream.history[int((stream.received + i64(index)) % i64(c_history_bytes))] = dst[index]
	}
	stream.received += i64(got)
	return got
}

// stream_read implements the `io.ReadFn` of `HTTPStream`.
fn stream_read(user_data &void, dst &u8, n int) int {
	stream := &HTTPStream(user_data)
	if stream.position < stream.received {
		count := int(stream.received - stream.position)
		if count > n {
			count = n
		}
		for index in 0..count {
			dst[index] = stream.history[int((stream.position + i64(index)) % i64(c_history_bytes))]
		}
		stream.position += i64(count)
		return count
	}
	got :: stream.fetch(dst, n)
	stream.position += i64(got)
	return got
}

// stream_seek implements the `io.SeekFn` of `HTTPStream`.
fn stream_seek(user_data &void, offset u64) bool {
	stream := &HTTPStream(user_data)
	target :: i64(offset)
	if target < stream.received - i64(c_history_bytes) {
		return false
	}
	for stream.received < target {
		skip := [256]u8{}
		count :: if target - stream.received < 256 { int(target - stream.received) } else { 256 }
		if stream.fetch(&skip[0], count) == 0 {
			return false
		}
	}
	stream.position = target
	return true
}

fn open_stream() !&HTTPStream {
	for host in c_relays {
		addr := net.resolve(host, c_port) or { continue }
		socket := net.tcp_connect_timeout(addr, 5000) or { continue }
		request :: 'GET / HTTP/1.0\r\nHost: ${host}\r\nUser-Agent: W slayradio.w\r\nIcy-MetaData: 1\r\n\r\n'
		socket.write(request.bytes(), int(request.len)) or {
			socket.close()
			continue
		}
		stream := &HTTPStream{
			socket:  socket
			scratch: []u8{len: 4096}
			history: []u8{len: c_history_bytes}
			device:  nil
		}

		// header ends with an empty line
		header := []u8{}
		byte := u8(0)
		for !header.bytestr().ends_with('\r\n\r\n') {
			if !stream.receive_exactly(&byte, 1) || header.len > 8192 {
				break
			}
			header << byte
		}
		text :: header.bytestr()
		if !text.contains(' 200 ') {
			println('${host}: ${text.all_before('\r\n', context.temp_allocator)}')
			socket.close()
			continue
		}
		for line in text.split('\r\n', context.temp_allocator) {
			if line.to_lower(context.temp_allocator).starts_with('icy-metaint:') {
				stream.metaint = line.all_after(':', context.temp_allocator).trim_space().int()
			}
			if line.to_lower(context.temp_allocator).starts_with('icy-name:') {
				println('tuned in to ${line.all_after(':', context.temp_allocator).trim_space()} on ${host}')
			}
		}
		stream.until_meta = stream.metaint
		return stream
	}
	return error('no SLAY Radio relay answered')
}

fn play(device &audio.Device, output &void, input &void, pcm_frames int) {
	ring := &audio.RingBuffer(device.config.user_data)
	ring.read(&f32(output), pcm_frames)
}

fn main() {
	args := arguments(context.@allocator)
	if args.len < 2 || args[1] != 'play' {
		println('usage: slayradio play [seconds]')
		println('plays SLAY Radio (https://www.slayradio.org), use Ctrl+C to stop')
		return
	}
	seconds :: if args.len > 2 { args[2].int() } else { 0 }
	stream := open_stream() or {
		println(err.msg())
		return
	}
	reader := io.new_reader_from_callbacks(user_data: stream, read_fn: stream_read, seek_fn: stream_seek) or { panic(err.msg()) }
	decoder := mp3.new_decoder(reader, context.@allocator) or { panic(err.msg()) }
	info :: decoder.info()
	ring := audio.new_ring_buffer(info.sample_rate * c_buffer_seconds, info.channels, context.@allocator) or {
		panic(err.msg())
	}
	block := []f32{len: 1152 * info.channels}
	// fill ring buffer before device starts
	for ring.available_write() >= 1152 {
		got :: decoder.read_f32(block.data, 1152)
		if got == 0 {
			break
		}
		ring.write(block.data, got)
	}
	device := audio.new_device(
		data_callback: play
		user_data:     ring
		sample_rate:   info.sample_rate
		playback:      audio.DeviceStreamConfig{
			format:   .f32
			channels: info.channels
		}
	) or {
		println(err.msg())
		return
	}
	stream.device = device
	device.start() or { panic(err.msg()) }
	println('playing ${info.sample_rate} Hz, ${info.channels} channels on ${device.context.backend_name()}')
	played := time.new_stopwatch()
	for seconds <= 0 || played.elapsed().seconds() < f64(seconds) {
		if ring.available_write() >= 1152 {
			got :: decoder.read_f32(block.data, 1152)
			if got == 0 {
				println('the stream ended')
				break
			}
			ring.write(block.data, got)
		} else {
			device.pump(20 * time.millisecond)
		}
	}
	device.stop() or {}
	device.free()
	decoder.free()
	reader.free()
	stream.socket.close()
	ring.free()
	block.free()
}
