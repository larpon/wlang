// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w
import w.code
import w.vm
import w.iostream

const c_test_program = "
\$import os
struct Point { x int; y int }
enum Color { red; green; blue }
a := [1, 2, 3]
a << 4
p := Point{x: 10, y: 20}
c := Color.green
println(a)
println(p.x + p.y)
println(c)
os.puts(c'hello via libc over a stream')
"

fn write_tmp(src string) !string {
	path := os.temp_dir() + '/wbc_stream_${os.getpid()}.w'
	os.write_file(path, src)!
	return path
}

fn save_to_buf(src string) ![]u8 {
	path := write_tmp(src)!
	defer { os.rm(path) or {} }
	w_in := w.Input{
		source: path
		type:   .file
	}
	return code.save(input: w_in, parallel: false, vm_config: vm.Config{})!
}

fn test_stream_load_reads_byte_by_byte() {
	bytes := save_to_buf(c_test_program) or {
		assert false, 'save failed: ${err.msg()}'
		return
	}

	path := os.temp_dir() + '/wbc_stream_${os.getpid()}.wbc'
	os.rm(path) or {}
	defer {
		os.rm(path) or {}
	}
	os.write_file_array(path, bytes) or {
		assert false, 'write_file_array failed: ${err.msg()}'
		return
	}

	mut src := iostream.open_file_read(path) or {
		assert false, 'open_file_read failed: ${err.msg()}'
		return
	}
	defer {
		src.close()
	}

	mut r, mut v := code.run_from_stream(mut src, vm.Config{}) or {
		assert false, 'run_from_stream failed: ${err.msg()}'
		return
	}
	defer {
		v.shutdown()
	}
	assert v.errors.len == 0, 'vm errors: ${v.errors}'
	assert r == .ok, 'expected .ok, got ${r}'
}

fn test_stream_load_handles_garbage() {
	path := os.temp_dir() + '/wbc_stream_garbage_${os.getpid()}.bin'
	os.rm(path) or {}
	defer {
		os.rm(path) or {}
	}
	os.write_file_array(path, []u8{len: 64, init: u8(0)}) or { return }
	mut src := iostream.open_file_read(path) or { return }
	defer {
		src.close()
	}
	if _, _ := code.load_from_stream(mut src, vm.Config{}) {
		assert false, 'expected error on bad magic'
	}
}

fn test_stream_load_eof() {
	bytes := save_to_buf('println(1)') or { return }
	truncated := bytes[..32] // cut off after header

	path := os.temp_dir() + '/wbc_stream_trunc_${os.getpid()}.bin'
	os.rm(path) or {}
	defer {
		os.rm(path) or {}
	}
	os.write_file_array(path, truncated) or { return }
	mut src := iostream.open_file_read(path) or { return }
	defer {
		src.close()
	}
	if _, _ := code.load_from_stream(mut src, vm.Config{}) {
		assert false, 'expected error on truncated stream'
	}
}
