$import io
$import os

struct Source {
	data []u8
	pos  int
}

fn source_read(user_data &void, dst &u8, n int) int {
	s :: &Source(user_data)
	// at most 3 bytes per call to test short reads
	count := if n < 3 { n } else { 3 }
	if count > s.data.len - s.pos {
		count = s.data.len - s.pos
	}
	for i in 0..count {
		dst[i] = s.data[s.pos + i]
	}
	s.pos += count
	return count
}

fn source_seek(user_data &void, offset u64) bool {
	s :: &Source(user_data)
	if offset > u64(s.data.len) {
		return false
	}
	s.pos = int(offset)
	return true
}

struct Sink {
	data []u8
	pos  int
}

fn sink_write(user_data &void, src &u8, n int) int {
	s :: &Sink(user_data)
	for i in 0..n {
		if s.pos < s.data.len {
			s.data[s.pos] = src[i]
		} else {
			s.data << src[i]
		}
		s.pos++
	}
	return n
}

fn sink_seek(user_data &void, offset u64) bool {
	s :: &Sink(user_data)
	s.pos = int(offset)
	return true
}

fn read_all_in_order(r &io.Reader) string {
	out := []u8{}
	buf := [4]u8{}
	for {
		n :: r.read(&buf[0], 4) or { panic(err.msg()) }
		if n == 0 {
			break
		}
		for i in 0..n {
			out << buf[i]
		}
	}
	return out.bytestr()
}

fn test_read_in_order_from_memory() {
	r := io.new_reader_from_bytes('hello world'.bytes())!
	defer {
		r.free()
	}
	assert read_all_in_order(r) == 'hello world'
	assert r.tell() == u64(11)
	r.seek(u64(6))!
	buf := [5]u8{}
	r.read_full(&buf[0], 5)!
	assert buf[0] == u8(`w`) && buf[4] == u8(`d`)
	r.seek(u64(9))!
	r.read_full(&buf[0], 5) or {
		assert err.msg().contains('unexpected end')
		return
	}
	assert false
}

fn test_read_in_order_from_file() {
	path :: os.join_path(os.temp_dir(), 'w_io_test_read.bin')
	w := io.new_writer_to_file(path)!
	w.write('0123456789'.str, 10)!
	w.free()
	r := io.new_reader_from_file(path)!
	assert read_all_in_order(r) == '0123456789'
	r.seek(u64(3))!
	buf := [2]u8{}
	assert r.read(&buf[0], 2)! == 2
	assert buf[0] == u8(`3`) && buf[1] == u8(`4`)
	r.free()
	os.rm(path) or {}
}

fn test_reader_from_callbacks() {
	src := Source{
		data: 'abcdefghij'.bytes()
	}
	r := io.new_reader_from_callbacks(user_data: &src, read_fn: source_read, seek_fn: source_seek)!
	assert !r.has_size()
	assert read_all_in_order(r) == 'abcdefghij'
	r.seek(u64(2))!
	buf := [5]u8{}
	r.read_full(&buf[0], 5)!
	assert buf[0] == u8(`c`) && buf[4] == u8(`g`)
	r.read_at(u64(8), &buf[0], 2)!
	assert buf[0] == u8(`i`) && buf[1] == u8(`j`)
	assert r.tell() == u64(7)
	r.free()
}

fn test_reader_from_callbacks_without_seek() {
	src := Source{
		data: 'abc'.bytes()
	}
	r := io.new_reader_from_callbacks(user_data: &src, read_fn: source_read, size: 3)!
	assert r.has_size() && r.size() == u64(3)
	assert read_all_in_order(r) == 'abc'
	r.seek(u64(0)) or {
		assert err.msg().contains('can not seek')
		r.free()
		return
	}
	assert false
}

fn test_writer_to_callbacks() {
	sink := Sink{}
	w := io.new_writer_to_callbacks(user_data: &sink, write_fn: sink_write, seek_fn: sink_seek)!
	w.write('xxxxdata'.str, 8)!
	w.write_at(u64(0), 'head'.str, 4)!
	w.write('!'.str, 1)!
	assert w.tell() == u64(9)
	assert sink.data.bytestr() == 'headdata!'
	w.free()
}

fn test_writer_seek_overwrites() {
	w := io.new_writer_to_memory(u64(0))!
	w.write('abcdef'.str, 6)!
	w.seek(u64(1))!
	w.write('XY'.str, 2)!
	assert w.tell() == u64(3)
	w.seek(u64(6))!
	w.write('g'.str, 1)!
	assert w.bytes().bytestr() == 'aXYdefg'
	w.seek(u64(9)) or {
		assert err.msg().contains('cannot seek')
		w.free()
		return
	}
	assert false
}
