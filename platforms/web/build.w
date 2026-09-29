// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// build.w builds W browser playground to `platforms/web/dist/` (or `$DIST`).
// Generated static files can be opened directly from disk via a file:/// URL or served with any http server.
//
// `cmd/wlang.w` is transpiled with `-os wasm32_emcc` and compiled to WebAssembly by `emcc`.
// `assets.js` contains all W module sources, the examples, the compiler and the worker source.
//
// It is loaded by a `<script>` tag, so the page also works from `file://` where `fetch` and worker scripts by URL
// are blocked.
//
// Usage: cmd/wlang -b c run platforms/web/build.w
//
// Env vars recognized: `W_EXE`, `EMCC` (default `emcc`), `DIST` (default `platforms/web/dist`)
$import encoding.base64
$import hash.fnv1a
$import mem
$import os
$import strings
$import w.exe

c_page_files :: [4]string{'index.html', 'app.js', 'editor.js', 'style.css'}
c_build_id_placeholder :: '__BUILD_ID__'

// `dl*` are renamed to the static symbol table of `shim/wasm_rt.c` and `<ffi.h>` is `shim/ffi.h`
c_editor_emcc_flags :: [2]string{
	'-O2 -w -sMODULARIZE -sEXPORT_NAME=createEditorWasm -sENVIRONMENT=web -sSINGLE_FILE -sALLOW_MEMORY_GROWTH',
	'-sEXPORTED_RUNTIME_METHODS=stringToNewUTF8,lengthBytesUTF8,UTF8ToString',
}
c_editor_exported_fns :: [7]string{
	'main',
	'malloc',
	'free',
	'w_editor_highlight',
	'w_editor_newline_insert',
	'w_editor_reindent',
	'w_editor_is_brace_outdent',
}

// C functions `editor.js` calls (`@[export]` fns of `src/editor.w`)
c_emcc_flags :: [6]string{
	'-O2 -w -D_FILE_OFFSET_BITS=64',
	'-Ddlopen=wasm_dlopen -Ddlsym=wasm_dlsym -Ddlclose=wasm_dlclose -Ddlerror=wasm_dlerror',
	'-sMODULARIZE -sEXPORT_NAME=createWlang -sENVIRONMENT=worker',
	'-sALLOW_MEMORY_GROWTH -sMAXIMUM_MEMORY=4GB -sSTACK_SIZE=8MB',
	'-sEXIT_RUNTIME=1 -sFORCE_FILESYSTEM -sINVOKE_RUN=0',
	'-sEXPORTED_RUNTIME_METHODS=FS,callMain',
}

struct Example {
	category string
	path     string // relative to the repo root
	args     string // program arguments
}

examples :: [21]Example{
	Example{category: 'Start', path: 'examples/hello_world.w'},
	Example{category: 'Introduction', path: 'examples/introduction/01_welcome.w'},
	Example{category: 'Introduction', path: 'examples/introduction/02_memory.w'},
	Example{category: 'Introduction', path: 'examples/introduction/03_structs_and_methods.w'},
	Example{category: 'Introduction', path: 'examples/introduction/04_1_arrays_and_maps.w'},
	Example{category: 'Introduction', path: 'examples/introduction/04_2_nested_arrays_and_maps.w'},
	Example{category: 'Introduction', path: 'examples/introduction/05_enums_and_match.w'},
	Example{category: 'Introduction', path: 'examples/introduction/06_option_result.w'},
	Example{category: 'Introduction', path: 'examples/introduction/07_polymorphic.w'},
	Example{category: 'Introduction', path: 'examples/introduction/08_any.w'},
	Example{category: 'Introduction', path: 'examples/introduction/10_comptime.w'},
	Example{category: 'Introduction', path: 'examples/introduction/11_reflection.w'},
	Example{category: 'Memory', path: 'examples/context_allocator.w'},
	Example{category: 'Programs', path: 'examples/ports/v/fibonacci.w', args: '30'},
	Example{category: 'Programs', path: 'examples/ports/v/fizz_buzz.w'},
	Example{category: 'Programs', path: 'examples/ports/v/hanoi.w'},
	Example{category: 'Programs', path: 'examples/ports/v/sudoku.w'},
	Example{category: 'Programs', path: 'examples/ports/v/rune.w'},
	Example{category: 'Programs', path: 'examples/mandelbrot.w'},
	Example{category: 'Programs', path: 'examples/colors.w'},
	Example{category: 'Programs', path: 'examples/archive/zip_write_and_read.w'},
}

fn write_json_string(b strings.Builder, s string) {
	hex :: '0123456789abcdef'
	b.write_byte(`"`)
	for i in 0..s.len {
		c := s[i]
		if c == `"` {
			b.write_string('\\"')
		} else if c == `\\` {
			b.write_string('\\\\')
		} else if c == `\n` {
			b.write_string('\\n')
		} else if c == `\t` {
			b.write_string('\\t')
		} else if c == `\r` {
			b.write_string('\\r')
		} else if c < 0x20 {
			b.write_string('\\u00')
			b.write_byte(hex[c >> 4])
			b.write_byte(hex[c & 0xf])
		} else {
			b.write_byte(c)
		}
	}
	b.write_byte(`"`)
}

fn read(path string, a mem.Allocator) string {
	return os.read_file(path, a) or { panic(err.msg()) }
}

fn strip_license(source string, a mem.Allocator) string {
	lines := source.split_into_lines(a)
	start := 0
	for start < lines.len {
		line := lines[start]
		if !(line.starts_with('//') && (line.contains('Copyright') || line.contains('license'))) {
			break
		}
		start++
	}
	for start < lines.len && lines[start] == '' {
		start++
	}
	b := strings.new_builder(int(source.len), a)
	for i in start..lines.len {
		b.writeln(lines[i])
	}
	return b.clone(a)
}

fn example_id(path string, a mem.Allocator) string {
	return os.file_name(path, a).all_before_last('.w', a).trim_left('0123456789_', a)
}

fn file_name_to_title(path string, a mem.Allocator) string {
	name := example_id(path, a).replace('_', ' ', a)
	b := strings.new_builder(int(name.len), a)
	for i in 0..name.len {
		c := name[i]
		b.write_byte(if i == 0 && c >= `a` && c <= `z` { c - 32 } else { c })
	}
	return b.clone(a)
}

fn write_assets_js(root string, src string, build string, a mem.Allocator) string {
	out := strings.new_builder(16 * 1024 * 1024, a)
	out.write_string('// assets.js auto-generated by `platforms/web/build.w` do not edit.\n')
	out.write_string('self.W_ASSETS = {"stdlib":{')
	count := 0
	for _, path in os.walk_ext(os.join_path_single(root, 'modules', a), '.w', allocator: a) {
		if path.contains('/tests/') {
			continue
		}
		if count > 0 {
			out.write_byte(`,`)
		}
		write_json_string(out, path.substr(int(root.len) + 1, int(path.len), a))
		out.write_byte(`:`)
		write_json_string(out, read(path, a))
		count++
	}

	out.write_string('},\n"examples":[')
	for i, e in examples {
		if i > 0 {
			out.write_byte(`,`)
		}
		out.write_string('{"id":')
		write_json_string(out, example_id(e.path, a))
		out.write_string(',"title":')
		write_json_string(out, file_name_to_title(e.path, a))
		out.write_string(',"category":')
		write_json_string(out, e.category)
		out.write_string(',"path":')
		write_json_string(out, e.path)
		out.write_string(',"args":')
		write_json_string(out, e.args)
		out.write_string(',"source":')
		write_json_string(out, strip_license(read(os.join_path_single(root, e.path, a), a), a))
		out.write_byte(`}`)
	}

	out.write_string('],\n"worker_js":')
	write_json_string(out, read(os.join_path_single(src, 'worker.js', a), a))
	out.write_string(',\n"wlang_js":')
	write_json_string(out, read(os.join_path_single(build, 'wlang.js', a), a))
	out.write_string(',\n"wasm":"')
	out.write_string(base64.encode_str(read(os.join_path_single(build, 'wlang.wasm', a), a), a))
	out.write_string('"};\n')
	assets_js := out.clone(a)
	os.write_file(os.join_path_single(build, 'assets.js', a), assets_js, a) or { fail(err.msg()) }
	println('    ${count} module files, ${examples.len} examples')
	return assets_js
}

@[noreturn]
fn fail(msg string) {
	eprintln('build.w: ${msg}')
	exit(1)
}

fn run(cmd string, a mem.Allocator) {
	if os.system(cmd, a) != 0 {
		fail('`${cmd}` failed')
	}
}

fn main() {
	arena := mem.make_arena(cap: 512 * 1024 * 1024)
	defer {
		arena.free()
	}
	a := arena.allocator()
	here := @code.dir
	root := exe.root(allocator: a) or { fail(err.msg()) }
	src := os.join_path_single(here, 'src', a)
	build := os.join_path_single(here, 'build', a)
	dist_env := os.getenv_or('DIST', os.join_path_single(here, 'dist', a), a)
	dist := if os.is_abs_path(dist_env) { dist_env } else { os.join_path_single(os.getwd(a), dist_env, a) }
	wlang := exe.w(allocator: a) or { fail(err.msg()) }
	emcc := os.getenv_or('EMCC', 'emcc', a)
	_ := os.find_abs_path_of_executable(emcc, a) or { fail('`${emcc}` not found (set EMCC)') }
	os.mkdir_all(build, allocator: a) or { fail(err.msg()) }
	os.mkdir_all(dist, allocator: a) or { fail(err.msg()) }
	wlang_c := os.join_path_single(build, 'wlang.c', a)

	println('==> transpiling cmd/wlang.w')
	wlang_w := os.join_path_single(root, 'cmd/wlang.w', a)
	run('${os.quoted_path(wlang, a)} -os wasm32_emcc -o ${os.quoted_path(wlang_c, a)} ${os.quoted_path(wlang_w, a)}', a)

	println('==> compiling to WebAssembly')
	shim := os.join_path_single(here, 'shim', a)
	wasm_rt_c := os.quoted_path(os.join_path_single(shim, 'wasm_rt.c', a), a)
	pre_js := os.quoted_path(os.join_path_single(src, 'wasm_sigs.js', a), a)
	wlang_js := os.quoted_path(os.join_path_single(build, 'wlang.js', a), a)
	emcc_cmd := strings.new_builder(1024, a)
	emcc_cmd.write_string(emcc)
	for flags in c_emcc_flags {
		emcc_cmd.write_string(' ${flags}')
	}
	emcc_cmd.write_string(' ${os.quoted_path(wlang_c, a)} ${wasm_rt_c} -I${os.quoted_path(shim, a)}')
	emcc_cmd.write_string(' --pre-js ${pre_js} -o ${wlang_js}')
	run(emcc_cmd.clone(a), a)

	println('==> compiling editor to WebAssembly')
	editor_c := os.join_path_single(build, 'editor.c', a)
	editor_w := os.join_path_single(src, 'editor.w', a)
	run('${os.quoted_path(wlang, a)} -os wasm32_emcc -o ${os.quoted_path(editor_c, a)} ${os.quoted_path(editor_w, a)}', a)
	editor_c_source := read(editor_c, a)
	for fn_name in c_editor_exported_fns {
		if fn_name.starts_with('w_editor_') && !editor_c_source.contains(' ${fn_name}(') {
			fail('`${wlang}` emitted no `${fn_name}`. Maybe it needs to be rebuild with `wlang self` for `@[export]` support. Otherwise it is a regression bug :(')
		}
	}
	editor_cmd := strings.new_builder(1024, a)
	editor_cmd.write_string(emcc)
	for flags in c_editor_emcc_flags {
		editor_cmd.write_string(' ${flags}')
	}
	editor_cmd.write_string(' -sEXPORTED_FUNCTIONS=')
	for i, fn_name in c_editor_exported_fns {
		editor_cmd.write_string(if i == 0 { '_${fn_name}' } else { ',_${fn_name}' })
	}
	editor_wasm_js := os.join_path_single(build, 'editor_wasm.js', a)
	editor_cmd.write_string(' ${os.quoted_path(editor_c, a)} -o ${os.quoted_path(editor_wasm_js, a)}')
	run(editor_cmd.clone(a), a)

	println('==> packing standard library and examples')
	build_hash_input := strings.new_builder(32 * 1024 * 1024, a)
	build_hash_input.write_string(write_assets_js(root, src, build, a))
	build_hash_input.write_string(read(editor_wasm_js, a))
	for name in [2]string{'wasm_sigs.js', 'worker.js'} {
		build_hash_input.write_string(read(os.join_path_single(src, name, a), a))
	}
	for name in c_page_files {
		build_hash_input.write_string(read(os.join_path_single(src, name, a), a))
	}
	build_id := fnv1a.sum64(build_hash_input).hex(a)

	os.cp(os.join_path_single(build, 'assets.js', a), dist, allocator: a) or { fail(err.msg()) }
	os.cp(editor_wasm_js, dist, allocator: a) or { fail(err.msg()) }
	os.cp(os.join_path_single(root, 'docs/w.svg', a), dist, allocator: a) or { fail(err.msg()) }
	for name in c_page_files {
		page := read(os.join_path_single(src, name, a), a).replace(c_build_id_placeholder, build_id, a)
		os.write_file(os.join_path_single(dist, name, a), page, a) or { fail(err.msg()) }
	}
	println('==> done: ${dist} (build ${build_id})')
	println('    open file:///${dist}/index.html or serve directory with any http server')
}
