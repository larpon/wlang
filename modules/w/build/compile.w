// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.code
$import w.cc
$import w.cgen
$import w.dotw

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
	return error('several `.w` files with a `fn main()` found in "${input}": ${candidates}, add a `main.w`'@error)
}

pub struct TranspileConfig {
	target_os string
	archs     []string
	w_archs   []string
	is_shared bool // program is a `-shared` library
}

pub struct Transpiled {
	archs   []string
	results []cgen.CResult // per arch of `archs`
	modules []string // files the program modules imports
}

// transpile transpiles the W program of `opt.input` to C for all archs of `config`.
pub fn transpile(opt &Options, config TranspileConfig) !Transpiled {
	a := opt.allocator
	main_file := find_main_file(opt.input, a)!
	if opt.verbosity > 0 {
		println('Compiling W to C for ${config.archs}')
	}
	t := Transpiled{
		archs:   []string{@allocator: a}
		results: []cgen.CResult{@allocator: a}
		modules: []string{@allocator: a}
	}
	if config.archs.len == 0 {
		return t
	}
	// build for the host runs `$run` code in a separate pass like `code.transpile_c`...
	if config.archs.len == 1 && !cgen.is_cross_os(config.target_os) && !cgen.is_cross_arch(config.w_archs[0]) {
		res := code.transpile_c(code_config(opt, main_file, &config, config.w_archs[0])) or {
			return error('Compiling did not succeed: failed to compile .w to .c (${config.archs[0]}):\n${err.msg()}'@error)
		}
		for m in res.meta.modules {
			t.modules << m
		}
		t.modules.sort()
		t.archs << config.archs[0]
		t.results << res
		return t
	}
	// So archs reuse the `$run` results a host pass
	exec_results := code.transpile_c_host(code_config(opt, main_file, &config, config.w_archs[0]))
	defer {
		exec_results.free()
	}
	for i, arch in config.archs {
		res := code.transpile_c_target(code_config(opt, main_file, &config, config.w_archs[i]), exec_results) or {
			return error('Compiling did not succeed: failed to compile .w to .c (${arch}):\n${err.msg()}'@error)
		}
		for m in res.meta.modules {
			if m !in t.modules {
				t.modules << m
			}
		}
		t.archs << arch
		t.results << res
	}
	t.modules.sort()
	return t
}

// code_config returns the `code.Config` transpiling the program `main_file` for `w_arch`.
fn code_config(opt &Options, main_file string, config &TranspileConfig, w_arch string) code.Config {
	a := opt.allocator
	defines := #[string]string{@allocator: a}
	for define in opt.defines {
		eq := define.index_u8(`=`)
		if eq > 0 {
			defines[define.substr(0, eq, a)] = define.substr(eq + 1, int(define.len), a)
		} else {
			defines[define] = 'true'
		}
	}
	defines[w.c_target_os_define] = config.target_os
	defines[w.c_target_arch_define] = w_arch
	if config.is_shared {
		defines[w.c_shared_define] = 'true'
	}
	return code.Config{
		input:        w.Input{
			source: main_file
			type:   .file
		}
		defines:      defines
		parallel:     opt.parallel
		prod:         opt.is_prod
		collect_meta: true
		allocator:    a
	}
}

// run_c_jobs runs the compiles of `all`
pub fn run_c_jobs(all []cc.CJobs, opt &Options) ! {
	cc.run_c_jobs(all, parallel: opt.parallel, show_cc: opt.verbosity > 1, allocator: opt.allocator) or {
		return error('Compiling did not succeed: ${err.msg()}'@error)
	}
}

// NativeBuild is the native code of a transpiled program `compile_native` builds one output per arch
pub struct NativeBuild {
	target_os   string
	kind        cc.OutputKind
	output_name string // file name of the output / soname of `.shared`
	archs       []ArchBuild // one per arch of `Transpiled`
}

pub struct ArchBuild {
	arch      string // arch name of the target
	w_arch    string
	toolchain cc.Toolchain
	flags     cc.Flags // flags of the target and its plugins
	objects   []string // objects and static libraries linked in
}

// host_arch_build returns the `ArchBuild` of W `arch` with C compiler of the host (or `-cc` value `compiler`).
pub fn host_arch_build(compiler string, target_os string, arch string, a mem.Allocator) !ArchBuild {
	return ArchBuild{
		arch:      arch
		w_arch:    arch
		toolchain: cc.host_toolchain(compiler, .prod, target_os, a)!
		flags:     cc.make_flags(a)
	}
}

// compile_native compiles the C of `t` for all archs of `nb` and returns one output per arch.
// NOTE: objects and outputs ("products") are cached, see `cc.c_jobs`
pub fn compile_native(opt &Options, t &Transpiled, nb &NativeBuild) ![]string {
	a := opt.allocator
	all := []cc.CJobs{@allocator: a}
	for i, ab in nb.archs {
		// target flags (e.g. libraries) come before user flags
		flags := ab.flags.clone(a)
		user := opt.flags_of(ab.w_arch)
		flags.merge(&user)
		b := cc.program_build(t.results[i].program(), &ab.toolchain,
			kind:      nb.kind
			prod:      opt.is_prod
			lib_name:  nb.output_name
			flags:     flags
			allocator: a
		)
		b.arch = ab.arch
		b.objects = ab.objects
		b.output_name = nb.output_name
		b.work_dir = os.join_path(opt.work_dir, 'build', 'o', ab.arch, a)
		if opt.cache {
			b.cache_dir = os.join_path_single(cache_dir(a), nb.target_os, a)
		}
		all << cc.c_jobs(&b, a)!
	}
	if opt.verbosity > 0 {
		println('Compiling C output for ${t.archs}${if opt.parallel { ' in parallel' } else { '' }}'@(a))
	}
	run_c_jobs(all, opt)!
	outputs := []string{@allocator: a}
	for j in all {
		outputs << j.output
	}
	return outputs
}
