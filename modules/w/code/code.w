// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.vm
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.bytecode
$import w.errors
$import w.wbc
$import w.iostream
$import w.cgen
$import w.cc
$import w.jit
$import w.wasm
$import mem
$import w.ast
$import w.token
$import w.types

$if @d.time_code || @d.time_all {
	$import time
}

@[params]
pub struct Config {
	input                w.Input
	vm_config            vm.Config
	defines              #[string]string // `-d` compile-time defines passed to @d.* expressions
	parallel             bool = true
	keep_dead_code       bool // `true` = disable CAT removal of unreachable declarations
	keep_pub_fns         bool // `true` keep all `pub fn`s of program (useful for -shared)
	prod                 bool
	comptime_backend     w.Backend // backend that runs `$run`/`$if` comptime code (defaults to the target backend)
	cc                   string // C compiler
	cc_flags             cc.Flags // user flags of `cc` (`-cflags`, `-ldflags`)
	has_comptime_backend bool
	collect_meta         bool // collect meta data of C transpiles (see other `collect_meta`)
	is_colored           bool // color the errors with `term.message` colors
	allocator            mem.Allocator
}

fn (config Config) to_finalize_config() cat.FinalizeConfig {
	stages := int(cat.FinalizeStage.all)
	if config.keep_dead_code {
		stages = stages & ~int(cat.FinalizeStage.remove_dead_code)
	}
	return cat.FinalizeConfig{
		stages:       stages
		keep_pub_fns: config.keep_pub_fns
	}
}

pub fn interpret(config Config) !InterpretRetRes {
	$if @d.time_code || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('* code interpret took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	al :: __pick_allocator(config.allocator, context.@allocator)
	compiled := compile(config)!
	vm_config := vm.Config{
		...config.vm_config
		wtrace:    w.make_trace(.run_time, 1)
		facts:     compiled.facts
		memory:    compiled.memory
		types_reg: compiled.types_reg
		allocator: al
	}
	v := vm.make(vm_config)
	v.init()
	v.stack_push(v.closure_value(compiled.closure))
	$if @d.code_what_time {
		eprintln('--- RUN TIME ---')
	}
	v.call(&compiled.closure, 0) or {
		v.shutdown(memory: false)
		compiled.free()
		return err
	}
	res :: v.execute() or {
		v.shutdown(memory: false)
		compiled.free()
		return err
	}
	return InterpretRetRes{
		result:   res
		vm:       v
		facts:    compiled.facts
		compiled: compiled
	}
}

pub fn compile(config Config) !CompileRetRes {
	$if @d.time_code || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('* code compile took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	$if @d.code_what_time {
		eprintln('--- COMPILE TIME ---')
	}
	al := __pick_allocator(config.allocator, context.@allocator)
	wtrace := w.make_trace(.compile_time, 1)
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	f := facts.new_facts(ts, al)
	env := w.BuildEnv{
		backend: .vm
		prod:    config.prod
		defines: config.defines.clone(al)
	}
	f.env = &env
	defer {
		// `env` dies with this frame
		f.env = nil
		env.defines.free()
	}
	acat := cat.make(
		wtrace:           wtrace
		comptime_backend: if config.has_comptime_backend { config.comptime_backend } else { .vm }
		comptime_cc:      config.cc
		comptime_flags:   config.cc_flags
		types_reg:        ts
		facts:            f
		allocator:        al
	)

	input_id := f.register_input(config.input)
	input_u8 :: config.input.to(.buffer_u8, code_ast.allocator)!

	$if @d.dump_source {
		eprintln('${wtrace.indent('>')} code compile source code:')
		config.input.dump(al)
	}

	src_buf := input_u8.buffer_u8

	keep_ignored := config.input.type == .file && parser.is_test_file(config.input.source)
	l := lexer.make(input_id: input_id, buffer: src_buf, wtrace: wtrace, keep_ignored: keep_ignored, allocator: al)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		return error(errors_text(f, l.errors, config.is_colored, al))
	}
	l.free()

	acat.pre_parse(include_builtin: true)!

	mode :: parse_mode(config.input, tokens)!
	p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		mode:      mode
		allocator: al
	)
	p.parse()
	if p.errors.len > 0 {
		return error(errors_text(f, p.errors, config.is_colored, al))
	}
	if code_ast.errors.len > 0 {
		return error(errors_text(f, code_ast.errors, config.is_colored, al))
	}
	p.free()
	token.free_lexemes(tokens, src_buf, al)
	tokens.free()

	acat.finalize(code_ast, config.to_finalize_config())
	if code_ast.errors.len > 0 {
		return error(errors_text(f, code_ast.errors, config.is_colored, al))
	}
	acat.free()

	memory :: vm.new_memory(ts, al)
	c := vm.make_compiler(vm.CompilerConfig{
		wtrace:           wtrace
		input:            config.input
		facts:            f
		memory:           memory
		enable_backtrace: config.vm_config.enable_backtrace
		types_reg:        ts
		allocator:        al
	})

	// mut c := new_compiler(config)
	c.init(.script) // TODO: can this be removed everywhere in favor of code_ast.type ??
	c.compile(code_ast)!
	num_locals :: c.get_peak_symbol_definitions()
	chunk :: c.chunk()
	if c.errors.len > 0 {
		msg := errors_text(f, c.errors, config.is_colored, al)
		c.shutdown()
		return error(msg)
	}
	uses_context :: c.uses_context()
	data_size :: c.frame_data_size()
	context_offset :: c.frame_context_offset()
	c.shutdown()

	return CompileRetRes{
		closure:   bytecode.Closure{
			fun: bytecode.Fn{
				arity:          0
				chunk:          chunk
				name:           w.c_program_fn_ident
				num_locals:     num_locals
				uses_context:   uses_context
				data_size:      data_size
				context_offset: context_offset
			}
		}
		facts:     f
		memory:    memory
		code_ast:  code_ast
		types_reg: ts
	}
}

// transpile_c transpiles the W input via lex -> parse -> CAT finalize -> AST -> C gen / emit C99.
pub fn transpile_c(config Config) !cgen.CResult {
	// NOTE: any compile time code is currently executed on the host OS instead of on the target OS...
	// Not sure this can really be any different? .. We can not magically run code on another OS?

	target_os := if w.c_target_os_define in config.defines { config.defines[w.c_target_os_define] } else { '' }
	target_arch := if w.c_target_arch_define in config.defines { config.defines[w.c_target_arch_define] } else { '' }
	if !cgen.is_cross_os(target_os) && !cgen.is_cross_arch(target_arch) {
		return transpile_c_pass(config, nil)
	}
	exec_results := transpile_c_host(config)
	defer {
		exec_results.free()
	}
	return transpile_c_target(config, exec_results)
}

// transpile_c_host runs the compile time code of the cross build `config` on the host and returns its `$run` results.
// NOTE: results does not depend on target. All targets of `config.input` can reuse results with `transpile_c_target`
pub fn transpile_c_host(config Config) &cat.ComptimeExecResults {
	al := __pick_allocator(config.allocator, context.@allocator)
	exec_results := cat.new_comptime_exec_results(al)
	// host pass has no target defines, so `$run` code sees the host OS and arch
	host_defines := config.defines.clone(al)
	host_defines.delete(w.c_target_os_define)
	host_defines.delete(w.c_target_arch_define)

	host_arena := mem.make_arena(grow: true, label: 'w-host-pass-arena')

	transpile_c_pass(Config{
		...config
		defines:   host_defines
		cc:        ''
		cc_flags:  cc.Flags{}
		allocator: host_arena.allocator()
	}, exec_results) or { cgen.CResult{} }
	host_arena.free()
	host_defines.free()
	exec_results.start_reuse()
	return exec_results
}

// transpile_c_target transpiles `config.input` to C for the target of `config`.
// NOTE: transpile_c_target reuses any `$run` results of `transpile_c_host`
pub fn transpile_c_target(config Config, exec_results &cat.ComptimeExecResults) !cgen.CResult {
	return transpile_c_pass(Config{
		...config
		cc:       ''
		cc_flags: cc.Flags{}
	}, exec_results)
}

// transpile_c_pass transpiles `config.input` to C, `record` records or replays compile time results if set.
fn transpile_c_pass(config Config, exec_results &cat.ComptimeExecResults) !cgen.CResult {
	al := __pick_allocator(config.allocator, context.@allocator)
	wtrace := w.make_trace(.compile_time, 1)
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	f := facts.new_facts(ts, al)
	env := w.BuildEnv{
		backend: .c
		prod:    config.prod
		defines: config.defines.clone(al)
	}
	f.env = &env
	defer {
		env.defines.free()
	}
	acat := cat.make(
		wtrace:                wtrace
		comptime_backend:      if config.has_comptime_backend { config.comptime_backend } else { .c }
		comptime_cc:           config.cc
		comptime_flags:        config.cc_flags
		comptime_exec_results: exec_results
		collect_meta:          config.collect_meta
		types_reg:             ts
		facts:                 f
		allocator:             al
	)

	input_id := f.register_input(config.input)
	input_u8 :: config.input.to(.buffer_u8, code_ast.allocator)!

	src_buf := input_u8.buffer_u8

	keep_ignored := config.input.type == .file && parser.is_test_file(config.input.source)
	l := lexer.make(input_id: input_id, buffer: src_buf, wtrace: wtrace, keep_ignored: keep_ignored, allocator: al)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		return error(errors_text(f, l.errors, config.is_colored, al))
	}
	l.free()

	acat.pre_parse(include_builtin: true)!

	mode :: parse_mode(config.input, tokens)!
	p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		mode:      mode
		allocator: al
	)
	p.parse()
	if p.errors.len > 0 {
		return error(errors_text(f, p.errors, config.is_colored, al))
	}
	if code_ast.errors.len > 0 {
		return error(errors_text(f, code_ast.errors, config.is_colored, al))
	}
	p.free()
	token.free_lexemes(tokens, src_buf, al)
	tokens.free()

	acat.finalize(code_ast, config.to_finalize_config())
	// NOTE: fails some tests: defer { unsafe { acat.free() } }
	if code_ast.errors.len > 0 {
		return error(errors_text(f, code_ast.errors, config.is_colored, al))
	}
	meta := acat.meta.clone(al)
	acat.free()

	$if @d.time_code {
		sw_cgen := time.new_stopwatch()
	}
	res := cgen.transpile(code_ast, f, is_split_build: cgen.is_split_build(config.cc, config.prod, config.parallel, al), allocator: al)
	res.meta = meta
	$if @d.time_code {
		eprintln('* cgen transpile took ${sw_cgen.elapsed().microseconds()}us')
	}
	code_ast.free()
	f.free_module_asts()
	f.free()
	ts.free()
	return res
}

// run_jit compiles `config.input` to native machine code with the `jit` backend and runs it.
// Checked is a program that the CAT checked for the `jit` and `wasm` backends. `facts.env` points to `env`.
struct Checked {
	code_ast &ast.Ast = nil
	facts    &facts.Facts = nil
	env      &w.BuildEnv = nil
}

fn (c &Checked) free() {
	if c.env != nil {
		c.env.defines.free()
	}
}

// check lexes, parses and checks `config.input` for `backend`. `exec_results` records or replays compile time results if set.
fn check(config Config, backend w.Backend, exec_results &cat.ComptimeExecResults) !Checked {
	al := __pick_allocator(config.allocator, context.@allocator)
	wtrace := w.make_trace(.compile_time, 1)
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	f := facts.new_facts(ts, al)
	env := &w.BuildEnv{
		backend: backend
		prod:    config.prod
		defines: config.defines.clone(al)
	}
	f.env = env
	acat := cat.make(
		wtrace:                wtrace
		comptime_backend:      if config.has_comptime_backend {
			config.comptime_backend
		} else if backend == .jit {
			w.Backend.jit
		} else {
			w.Backend.vm
		}
		comptime_cc:           config.cc
		comptime_flags:        config.cc_flags
		comptime_exec_results: exec_results
		types_reg:             ts
		facts:                 f
		allocator:             al
	)
	input_id := f.register_input(config.input)
	input_u8 :: config.input.to(.buffer_u8, code_ast.allocator)!
	src_buf := input_u8.buffer_u8
	keep_ignored := config.input.type == .file && parser.is_test_file(config.input.source)
	l := lexer.make(input_id: input_id, buffer: src_buf, wtrace: wtrace, keep_ignored: keep_ignored, allocator: al)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		return error(errors_text(f, l.errors, config.is_colored, al))
	}
	l.free()
	acat.pre_parse(include_builtin: true)!
	mode :: parse_mode(config.input, tokens)!
	p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		mode:      mode
		allocator: al
	)
	p.parse()
	if p.errors.len > 0 {
		return error(errors_text(f, p.errors, config.is_colored, al))
	}
	if code_ast.errors.len > 0 {
		return error(errors_text(f, code_ast.errors, config.is_colored, al))
	}
	p.free()
	token.free_lexemes(tokens, src_buf, al)
	tokens.free()
	acat.finalize(code_ast, config.to_finalize_config())
	if code_ast.errors.len > 0 {
		return error(errors_text(f, code_ast.errors, config.is_colored, al))
	}
	acat.free()
	return Checked{
		code_ast: code_ast
		facts:    f
		env:      env
	}
}

pub fn run_jit(config Config) ! {
	al := __pick_allocator(config.allocator, context.@allocator)
	c := check(config, .jit, nil)!
	defer {
		c.free()
	}
	jit.run(c.code_ast, c.facts, allocator: al)!
}

// compile_wasm compiles `config.input` to a WASI preview1 module. It returns bytes of module.
pub fn compile_wasm(config Config) ![]u8 {
	al := __pick_allocator(config.allocator, context.@allocator)
	// like a cross build (see `transpile_c`), the compile time code runs on the host in a first pass
	exec_results := cat.new_comptime_exec_results(al)
	defer {
		exec_results.free()
	}
	host_defines := config.defines.clone(al)
	host_defines.delete(w.c_target_os_define)
	host_defines.delete(w.c_target_arch_define)
	host_arena := mem.make_arena(grow: true, label: 'w-host-pass-arena')
	host := check(Config{
		...config
		defines:   host_defines
		allocator: host_arena.allocator()
	}, .wasm, exec_results) or { Checked{} }
	host.free()
	host_arena.free()
	host_defines.free()
	exec_results.start_reuse()
	defines := config.defines.clone(al)
	defines[w.c_target_os_define] = w.c_os_wasi
	defines[w.c_target_arch_define] = w.c_arch_wasm32
	c := check(Config{
		...config
		defines: defines
	}, .wasm, exec_results)!
	defer {
		c.free()
		defines.free()
	}
	return wasm.compile(c.code_ast, c.facts, allocator: al)
}

// to_wbc compiles `config.input` and returns the program serialized as `.wbc` bytes.
pub fn to_wbc(config Config) !wbc.WByteCode {
	al := __pick_allocator(config.allocator, context.@allocator)
	compiled := compile(config)!
	bytes :: wbc.save(compiled.closure, compiled.facts.code.has_context, compiled.memory, al)!
	compiled.free()
	return bytes
}

// load_wbc loads a `.wbc` byte buffer and returns a VM ready to run.
// NOTE: The Memory used by the loaded constants is owned by the returned VM.
pub fn load_wbc(buf wbc.WByteCode, vm_config vm.Config) !LoadRetRes {
	al := __pick_allocator(vm_config.allocator, context.@allocator)
	ts := types.new_types(al)
	memory := vm.new_memory(ts, al)
	loaded :: wbc.load(buf, memory, al)!
	f := facts.new_facts(ts, al)
	f.code.has_context = loaded.has_context
	cfg := vm.Config{
		...vm_config
		wtrace:    w.make_trace(.run_time, 1)
		facts:     f
		memory:    memory
		types_reg: ts
	}
	v := vm.make(cfg)
	v.init()
	return LoadRetRes{
		vm:        v
		closure:   loaded.closure
		types_reg: ts
	}
}

// run_wbc executes the `.wbc` byte buffer `buf`.
pub fn run_wbc(buf wbc.WByteCode, vm_config vm.Config) !RunLoadedRetRes {
	l := load_wbc(buf, vm_config)!
	return run_wbc_program(l)
}

// save_to_stream compiles `config.input` and writes the resulting `.wbc` bytes to `s`.
pub fn save_to_stream(config Config, s &iostream.IOStream) ! {
	al := __pick_allocator(config.allocator, context.@allocator)
	compiled := compile(config)!
	wbc.save_stream(compiled.closure, compiled.facts.code.has_context, compiled.memory, s, al)!
	compiled.free()
}

// load_from_stream load a `.wbc` byte stream from `s` and returns a VM and a Closure ready to execute.
pub fn load_from_stream(s &iostream.IOStream, vm_config vm.Config) !LoadRetRes {
	al := __pick_allocator(vm_config.allocator, context.@allocator)
	ts := types.new_types(al)
	memory := vm.new_memory(ts, al)
	loaded :: wbc.load_stream(s, memory, al)!
	f := facts.new_facts(ts, al)
	f.code.has_context = loaded.has_context
	cfg := vm.Config{
		...vm_config
		wtrace:    w.make_trace(.run_time, 1)
		facts:     f
		memory:    memory
		types_reg: ts
	}
	v := vm.make(cfg)
	v.init()
	return LoadRetRes{
		vm:        v
		closure:   loaded.closure
		types_reg: ts
	}
}

// run_from_stream loads + executes `.wbc` bytecode from `s`.
pub fn run_from_stream(s &iostream.IOStream, vm_config vm.Config) !RunLoadedRetRes {
	l := load_from_stream(s, vm_config)!
	return run_wbc_program(l)
}

pub struct CompileRetRes {
	closure   bytecode.Closure
	facts     &facts.Facts = nil
	memory    &vm.Memory = nil
	code_ast  &ast.Ast = nil
	types_reg &types.Types = nil
}

pub fn (c &CompileRetRes) free() {
	c.closure.fun.chunk.free()
	c.closure.fun.param_copies.free()
	c.memory.shutdown()
	c.memory.allocator.free(c.memory)
	c.code_ast.free()
	c.facts.free_module_asts()
	c.facts.free()
	c.types_reg.free()
}

pub struct InterpretRetRes {
	result   vm.RunResult
	vm       vm.VM
	facts    &facts.Facts = nil
	compiled CompileRetRes
}

pub fn (i &InterpretRetRes) shutdown() {
	i.vm.shutdown(memory: false)
	i.compiled.free()
}

fn parse_mode(input w.Input, tokens []token.Token) !parser.Mode {
	if input.type != .file || !parser.is_test_file(input.source) {
		return .normal
	}
	if !parser.is_test_source(tokens) {
		return error('${input.source}: a `${parser.c_test_file_suffix}` file must not contain `fn main`'@error)
	}
	is_script :: input.source.ends_with(parser.c_script_test_file_suffix)
	has_test_fns := parser.has_test_fns(tokens)
	if is_script && has_test_fns {
		return error('${input.source}: a `${parser.c_script_test_file_suffix}` file must not contain `test_` fns'@error)
	}
	if !is_script && !has_test_fns {
		return error('${input.source}: a `${parser.c_test_file_suffix}` file without `test_` fns must be named `*${parser.c_script_test_file_suffix}`'@error)
	}
	return .test
}

fn errors_text(f &facts.Facts, errs []w.WError, is_colored bool, al mem.Allocator) string {
	w_errors := ''
	for werr in errs {
		pretty :: errors.pretty(f, werr, is_colored, al)
		w_errors = '${w_errors}${pretty}\n'@(al)
	}
	return w_errors.trim('\n', al)
}

pub struct LoadRetRes {
	vm        vm.VM
	closure   bytecode.Closure
	types_reg &types.Types = nil
}

pub fn (l &LoadRetRes) shutdown() {
	l.vm.shutdown(facts: l.vm.config.facts)
	l.types_reg.free()
}

pub struct RunLoadedRetRes {
	result vm.RunResult
	loaded LoadRetRes
}

fn run_wbc_program(l LoadRetRes) !RunLoadedRetRes {
	v := &l.vm
	v.stack_push(v.closure_value(l.closure))
	v.call(&l.closure, 0) or {
		l.shutdown()
		return err
	}
	res :: v.execute() or {
		l.shutdown()
		return err
	}
	return RunLoadedRetRes{
		result: res
		loaded: l
	}
}
