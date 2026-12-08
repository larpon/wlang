// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import os
$import w
$import w.code
$import w.bytecode.vm
$import w.iostream

c_test_program :: "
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

fn tmp_path(name string, a mem.Allocator) string {
	// NOTE: PID to keep VM and C run separate
	return os.join_path(os.w_tmp_dir(a), '${name}_${os.getpid()}'@(a), a)
}

// save_to_buf compiles `src` and returns it as `.wbc` bytes.
fn save_to_buf(src string, a mem.Allocator) []u8 {
	path := tmp_path('wbc_stream.w', a)
	os.write_file(path, src, a) or { panic('write_file failed: ${err.msg()}') }
	defer {
		os.rm(path, a) or {}
	}
	return code.to_wbc(
		input:     w.Input{
			source: path
			type:   .file
		}
		parallel:  false
		allocator: context.@allocator
	) or { panic('save failed: ${err.msg()}') }
}

fn open_with_bytes(path string, bytes []u8, a mem.Allocator) &iostream.IOStream {
	os.write_file_array(path, bytes, a) or { panic('write_file_array failed: ${err.msg()}') }
	return iostream.open_file_read(path, a) or { panic('open_file_read failed: ${err.msg()}') }
}

fn test_stream_load_reads_bytes() {
	a := context.temp_allocator
	bytes := save_to_buf(c_test_program, a)
	defer {
		bytes.free()
	}
	path := tmp_path('wbc_stream.wbc', a)
	defer {
		os.rm(path, a) or {}
	}
	src := open_with_bytes(path, bytes, a)
	defer {
		src.close()
	}

	r := code.run_from_stream(src, vm.Config{allocator: context.@allocator}) or {
		panic('run_from_stream failed: ${err.msg()}')
	}
	defer {
		r.loaded.shutdown()
	}
	assert r.loaded.vm.errors.len == 0, 'vm errors: ${r.loaded.vm.errors.len}'
	assert r.result == .ok, 'expected .ok, got ${r.result}'
}

fn test_error_stream_load_handles_junk_input() {
	a := context.temp_allocator
	path := tmp_path('wbc_stream_garbage.bin', a)
	defer {
		os.rm(path, a) or {}
	}
	src := open_with_bytes(path, []u8{len: 64, init: 0, @allocator: a}, a)
	defer {
		src.close()
	}
	l := code.load_from_stream(src, vm.Config{allocator: context.@allocator}) or { return }
	l.shutdown()
	assert false, 'expected error on bad magic'
}

fn test_error_stream_load_eof() {
	a := context.temp_allocator
	bytes := save_to_buf('println(1)', a)
	defer {
		bytes.free()
	}
	truncated := bytes.slice_view(0, 32) // cut off after header

	path := tmp_path('wbc_stream_trunc.bin', a)
	defer {
		os.rm(path, a) or {}
	}
	src := open_with_bytes(path, truncated, a)
	defer {
		src.close()
	}
	l := code.load_from_stream(src, vm.Config{allocator: context.@allocator}) or { return }
	l.shutdown()
	assert false, 'expected error on truncated stream'
}
