// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.cli
$import w.dotw

// TODO: figure out another name/setup for this having two wlang.w is confusing

// `w.wlang` is a place for gathering `wlang` common info, it useful for other modules and programs that (re-)use
// `wlang` flags or calls, like the app builder `cmd/wbuild`

pub version :: '0.1.0'

// version_string returns `wlang v<version>` and the git commit of the W source, if git is found.
pub fn version_string() string {
	os.find_abs_path_of_executable('git') or { return 'wlang v${version}' }
	res := os.execute('git -C "${@code.dir}" rev-parse --short HEAD')
	if res.exit_code != 0 {
		panic('`git rev-parse --short HEAD` failed with exit code ${res.exit_code}: ${res.output}')
	}
	return 'wlang v${version} ${res.output.trim_space()}'
}

pub flags :: [23]cli.Flag{
	// `wlang` flags
	cli.Flag{name: 'help', short: 'h', kind: .toggle, help: 'show this help'},
	cli.Flag{name: 'version', short: 'v', kind: .toggle, help: 'show the version'},
	cli.Flag{name: 'interpret', short: 'e', kind: .toggle, help: 'the input is W code, not a file'},
	cli.Flag{name: 'backend', short: 'b', kind: .value, help: '`vm`, `c`, `jit` or `wasm` (`wasm`/`vm` implicit via `-o x.wasm`/`-o x.wbc`)', complete: 'vm|c|jit|wasm'},
	cli.Flag{name: 'output', short: 'o', kind: .value, help: 'write an executable, C source (`.c`) or bytecode (`.wbc`) to the path', complete: 'files'},
	cli.Flag{name: 'define', short: 'd', kind: .list, help: 'compile time define `name` or `name=value`'},
	cli.Flag{name: 'load', short: 'l', kind: .list, help: 'load a file into the REPL', complete: '*.w'},
	cli.Flag{name: 'cc', short: '', kind: .value, help: 'C compiler of the C backend, e.g. `gcc` or `"zig cc"`'},
	cli.Flag{name: 'cflags', short: '', kind: .list, help: 'C compiler flags'},
	cli.Flag{name: 'ldflags', short: '', kind: .list, help: 'linker flags'},
	cli.Flag{name: 'show-cc', short: '', kind: .toggle, help: 'print the C compiler commands'},
	cli.Flag{name: 'os', short: '', kind: .value, help: 'target OS of a `-o` build (defines `@os.<os>`)', complete: '${w.c_os_linux}|${w.c_os_windows}|${w.c_os_macos}|${w.c_os_freebsd}|${w.c_os_openbsd}|${w.c_os_android}|${w.c_os_ios}|${w.c_os_wasm32_emcc}'@comptime},
	cli.Flag{name: 'arch', short: '', kind: .value, help: 'target architecture of a `-o` build (defines `@arch.<arch>`)', complete: '${w.c_arch_amd64}|${w.c_arch_arm64}|${w.c_arch_arm32}|${w.c_arch_i386}'@comptime},
	cli.Flag{name: 'comptime-backend', short: '', kind: .value, help: 'backend running `\$run` code, `vm`, `c` or `jit`', complete: 'vm|c|jit'},
	cli.Flag{name: 'prod', short: '', kind: .toggle, help: 'optimized build without asserts'},
	cli.Flag{name: 'backtrace', short: '', kind: .toggle, help: 'print a backtrace on panics and failed asserts'},
	cli.Flag{name: 'shared', short: '', kind: .toggle, help: 'build a shared library with `-o`, no C `main` (see `__w_init`/`__w_main`)'},
	cli.Flag{name: 'no-bounds-checking', short: '', kind: .toggle, help: 'build without array, fixed array and other bounds checks'},
	cli.Flag{name: 'dump', short: '', kind: .toggle, help: 'dump the compiled bytecode'},
	cli.Flag{name: 'no-parallel', short: '', kind: .toggle, help: 'disable runtime parallel logic'},
	cli.Flag{name: 'save-bc', short: '', kind: .value, help: 'save the compiled bytecode to the path', complete: 'files'},
	cli.Flag{name: 'load-bc', short: '', kind: .value, help: 'run bytecode saved with `-save-bc`', complete: '*.wbc'},
	cli.Flag{name: 'no-dot-w', short: '', kind: .toggle, help: 'disable all `.w` file processing'},
}

pub fn flag_table(a mem.Allocator) []cli.Flag {
	out := []cli.Flag{cap: flags.len, @allocator: a}
	for f in flags {
		out << f
	}
	return out
}

pub fn is_flag(name string) bool {
	for f in flags {
		if f.name == name {
			return true
		}
	}
	return false
}

pub struct AppTarget {
	name         string
	package_exts []string
	apps_only    bool
}

pub fn targets(a mem.Allocator) []AppTarget {
	out := []AppTarget{@allocator: a}
	out << AppTarget{
		name:         'android'
		package_exts: ['apk', 'aab']
		apps_only:    true
	}
	out << AppTarget{
		name:         'ios'
		package_exts: ['ipa', 'app']
		apps_only:    true
	}
	return out
}

pub c_sub_commands :: [5]string{'run', 'test', 'fmt', 'self', 'doctor'} // wlang builtin sub commands (*besides* app `targets`)

// sub_commands returns `c_sub_commands` and names of app targets.
pub fn sub_commands(a mem.Allocator) []string {
	out := []string{@allocator: a}
	for name in c_sub_commands {
		out << name
	}
	for name in names(a) {
		out << name
	}
	return out
}

pub fn names(a mem.Allocator) []string {
	out := []string{@allocator: a}
	for t in targets(a) {
		out << t.name
	}
	return out
}

pub fn target_of(name string, a mem.Allocator) ?AppTarget {
	for t in targets(a) {
		if t.name == name {
			return t
		}
	}
	return none
}

pub fn (t &AppTarget) is_package(path string) bool {
	name := os.file_name(path, context.temp_allocator)
	idx := name.last_index('.') or { return false }
	return idx > 0 && name.substr(idx + 1, int(name.len), context.temp_allocator) in t.package_exts
}

pub fn (t &AppTarget) is_app_build(output string, is_run bool) bool {
	if t.is_package(output) {
		return true
	}
	if !t.apps_only {
		return false
	}
	return is_run || output == '' || os.is_dir(output, context.temp_allocator)
}

// find_main_file returns the W file to compile for `input`.
// * `input` if it is a file
// * `main.w` or the only `.w` file with a `fn main` if a directory.
pub fn find_main_file(input string, a mem.Allocator) !string {
	if !os.is_dir(input, a) {
		return input
	}
	main_w := os.join_path_single(input, 'main.w', a)
	if os.is_file(main_w, a) {
		return main_w
	}
	candidates := []string{@allocator: a}
	entries := os.ls(input, a)!
	entries.sort()
	for entry in entries {
		if !entry.ends_with('.w') || entry == dotw.file_name || entry.ends_with('_test.w') {
			continue
		}
		path := os.join_path_single(input, entry, a)
		text := os.read_file(path, a) or { continue }
		if text.contains('fn main()') {
			candidates << path
		}
	}
	if candidates.len == 1 {
		return candidates[0]
	}
	if candidates.len == 0 {
		return error('no `main.w` or `.w` file with a `fn main()` found in "${input}"'@error)
	}
	return error('several `.w` files with a `fn main()` found in "${input}": ${candidates}, add a `main.w` or let input be a specific .w file'@error)
}
