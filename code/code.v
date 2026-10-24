// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module code

import w
import w.vm
import w.cat
import w.facts as _ { Facts }
import w.lexer
import w.token
import w.parser
import w.bytecode { Closure, Fn }
import w.errors
import w.wbc { WByteCode }
import w.iostream
import w.cgen

$if time_code ? || time_all ? {
	import time
}
@[params]
pub struct Config {
pub:
	input            w.Input
	vm_config        vm.Config
	defines          map[string]string // `-d` compile-time defines passed to @d.* expressions
	parallel         bool = true
	keep_dead_code   bool // `true` = disable CAT removal of unreachable declarations
	prod             bool
	comptime_backend ?w.Backend // backend that runs `$run`/`$if` comptime code (defaults to the target backend)
	cc               string     // C compiler
}

// to_finalize_config returns a CAT finalize config mapped from fields on `config`.
fn (config Config) to_finalize_config() cat.FinalizeConfig {
	mut stages := ~cat.FinalizeStage.zero()
	if config.keep_dead_code {
		stages.clear(.remove_dead_code)
	}
	return cat.FinalizeConfig{
		stages: stages
	}
}

pub fn interpret(config Config) !(vm.Result, vm.VM, &Facts) {
	$if time_code ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('* code ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	closure, facts, memory := compile(config)!
	vm_config := vm.Config{
		...config.vm_config
		wtrace: w.make_trace(.run_time, 1)
		facts:  facts
		memory: memory
	}
	mut v := vm.make(vm_config)
	v.init()
	v.stack_push(v.closure_value(closure))
	$if code_what_time ? {
		eprintln('--- RUN TIME ---')
	}
	v.call(closure, 0) or {
		v.shutdown()
		return err
	}
	res := v.execute() or {
		v.shutdown()
		return err
	}
	return res, v, facts
}

pub fn compile(config Config) !(Closure, &Facts, &vm.Memory) {
	$if time_code ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('* code ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	$if code_what_time ? {
		eprintln('--- COMPILE TIME ---')
	}
	wtrace := w.make_trace(.compile_time, 1)
	mut facts := Facts.new()
	mut env := w.BuildEnv{
		backend: .vm
		prod:    config.prod
		defines: config.defines.clone()
	}
	facts.env = &env
	defer {
		// `env` dies with this frame
		facts.env = unsafe { nil }
		unsafe { env.defines.free() }
	}
	$if !gcboehm ? {
		// TODO: Part of the ongoing process to get out of GC hell...
	}
	mut acat := cat.make(
		facts:            facts
		wtrace:           wtrace
		comptime_backend: config.comptime_backend or { w.Backend.vm }
		comptime_cc:      config.cc
	)
	defer {
		acat.free()
	}

	input_id := facts.register_input(config.input)
	input_u8 := config.input.to(.buffer_u8)!
	// TODO: maybe add to Config option for *what* to free?
	defer {
		unsafe {
			mut input := config.input
			input.free()
		}
	}

	$if dump_source ? {
		eprintln('${wtrace.indent('>')} code compile source code:')
		config.input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	// NOTE: do not do `defer { unsafe { tokens.free() } }` here, it makes running `VFLAGS="-gc none" v test .` flaky...
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	acat.pre_parse(tokens, cat.PreParseConfig{ include_builtin: true, parallel: config.parallel })!

	mut p := parser.make(
		wtrace: wtrace
		tokens: tokens
		buffer: input_u8.buffer_u8
		facts:  facts
		mode:   parse_mode(config.input, tokens)!
	)

	mut code_ast := p.parse()!
	$if dump_ast ? {
		eprintln('${wtrace.indent('>')} code compile parsed ${code_ast.type} AST:')
		code_ast.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	acat.finalize(mut code_ast, config.to_finalize_config())!

	$if dump_program ? {
		eprintln('${wtrace.indent('>')} compile final ${code_ast.type} AST:')
		code_ast.dump()
	}
	if code_ast.has_errors() {
		mut w_errors := ''
		for error in code_ast.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	memory := &vm.Memory{}
	mut c := vm.make_compiler(vm.CompilerConfig{
		wtrace:           wtrace
		input:            config.input
		facts:            facts
		memory:           memory
		enable_backtrace: config.vm_config.enable_backtrace
	})
	// mut c := new_compiler(config)
	c.init(.script) // TODO: can this be removed everywhere in favor of code_ast.type ??
	c.compile(code_ast)!
	num_locals := c.get_peak_symbol_definitions()
	chunk := c.chunk()
	if c.errors.len > 0 {
		mut w_errors := ''
		for error in c.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	uses_context := c.uses_context()
	data_size := c.frame_data_size()
	context_offset := c.frame_context_offset()
	c.shutdown()
	code_ast.free()

	return Closure{
		fun: Fn{
			arity:          0
			chunk:          chunk
			name:           w.c_program_fn_ident
			num_locals:     num_locals
			uses_context:   uses_context
			data_size:      data_size
			context_offset: context_offset
		}
	}, facts, memory
}

// transpile_c transpiles the W input via lex -> parse -> CAT finalize -> AST -> C gen / emit C99.
pub fn transpile_c(config Config) !cgen.CResult {
	target_os := config.defines[w.c_target_os_define] or { '' }
	target_arch := config.defines[w.c_target_arch_define] or { '' }
	if !cgen.is_cross_os(target_os) && !cgen.is_cross_arch(target_arch) {
		return transpile_c_pass(config, unsafe { nil })
	}
	// NOTE: compile time code runs on host system. So currently the host OS executes instead of target OS... Not sure this can really be different?
	mut exec_results := &cat.ComptimeExecResults{}
	mut host_defines := config.defines.clone()
	host_defines.delete(w.c_target_os_define)
	host_defines.delete(w.c_target_arch_define)
	transpile_c_pass(Config{ ...config, defines: host_defines, cc: '' }, exec_results) or {}
	exec_results.start_reuse()
	return transpile_c_pass(Config{ ...config, cc: '' }, exec_results)
}

// transpile_c_pass transpiles `config.input` to C, `record` records or replays compile time results if set.
fn transpile_c_pass(config Config, exec_results &cat.ComptimeExecResults) !cgen.CResult {
	wtrace := w.make_trace(.compile_time, 1)
	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	mut env := w.BuildEnv{
		backend: .c
		prod:    config.prod
		defines: config.defines.clone()
	}
	facts.env = &env
	defer { unsafe { env.defines.free() } }

	mut acat := cat.make(
		facts:                 facts
		wtrace:                wtrace
		comptime_backend:      config.comptime_backend or { w.Backend.c }
		comptime_cc:           config.cc
		comptime_exec_results: exec_results
	)
	defer {
		acat.free()
	}

	input_id := facts.register_input(config.input)
	input_u8 := config.input.to(.buffer_u8)!

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	// TODO: fix the below to allow for parallel:
	// NOTE: not parallel so module `$flag` directives are recorded into the main facts.
	acat.pre_parse(tokens, cat.PreParseConfig{ include_builtin: true, parallel: false })!

	mut p := parser.make(
		wtrace: wtrace
		tokens: tokens
		buffer: input_u8.buffer_u8
		facts:  facts
		mode:   parse_mode(config.input, tokens)!
	)
	defer { unsafe { p.free() } }
	mut code_ast := p.parse()!
	defer { unsafe { code_ast.free() } }
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	acat.finalize(mut code_ast, config.to_finalize_config())!
	// NOTE: fails some tests: defer { unsafe { acat.free() } }
	if code_ast.has_errors() {
		mut w_errors := ''
		for error in code_ast.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	return cgen.transpile(mut code_ast, facts)
}

// to_wbc compiles `config.input` and returns the program serialized as `.wbc` bytes.
pub fn to_wbc(config Config) !WByteCode {
	closure, facts, mut memory := compile(config)!
	bytes := wbc.save(closure, facts.code.has_context, memory)!
	memory.shutdown()
	return bytes
}

// load_wbc loads a `.wbc` byte buffer and returns a VM ready to run.
// NOTE: The Memory used by the loaded constants is owned by the returned VM.
pub fn load_wbc(buf WByteCode, vm_config vm.Config) !(vm.VM, Closure) {
	mut memory := &vm.Memory{}
	loaded := wbc.load(buf, mut memory)!
	mut facts := Facts.new()
	facts.code.has_context = loaded.has_context
	cfg := vm.Config{
		...vm_config
		wtrace: w.make_trace(.run_time, 1)
		facts:  facts
		memory: memory
	}
	mut v := vm.make(cfg)
	v.init()
	return v, loaded.closure
}

// run_wbc executes the `.wbc` byte buffer `buf`.
pub fn run_wbc(buf WByteCode, vm_config vm.Config) !(vm.Result, vm.VM) {
	mut v, closure := load_wbc(buf, vm_config)!
	v.stack_push(v.closure_value(closure))
	v.call(closure, 0) or {
		v.shutdown()
		return err
	}
	res := v.execute() or {
		v.shutdown()
		return err
	}
	return res, v
}

// save_to_stream compiles `config.input` and writes the resulting `.wbc` bytes to `s`.
pub fn save_to_stream(config Config, mut s iostream.IOStream) ! {
	closure, facts, memory := compile(config)!
	wbc.save_stream(closure, facts.code.has_context, memory, mut s)!
}

// load_from_stream load a `.wbc` byte stream from `s` and returns a VM and a Closure ready to execute.
pub fn load_from_stream(mut s iostream.IOStream, vm_config vm.Config) !(vm.VM, Closure) {
	mut memory := &vm.Memory{}
	loaded := wbc.load_stream(mut s, mut memory)!
	mut facts := Facts.new()
	facts.code.has_context = loaded.has_context
	cfg := vm.Config{
		...vm_config
		wtrace: w.make_trace(.run_time, 1)
		facts:  facts
		memory: memory
	}
	mut v := vm.make(cfg)
	v.init()
	return v, loaded.closure
}

// run_from_stream loads + executes `.wbc` bytecode from `s`.
pub fn run_from_stream(mut s iostream.IOStream, vm_config vm.Config) !(vm.Result, vm.VM) {
	mut v, closure := load_from_stream(mut s, vm_config)!
	v.stack_push(v.closure_value(closure))
	v.call(closure, 0) or {
		v.shutdown()
		return err
	}
	res := v.execute() or {
		v.shutdown()
		return err
	}
	return res, v
}

// parse_mode returns `.test` for a `_test.w` file `input`.
fn parse_mode(input w.Input, tokens []token.Token) !parser.Mode {
	if input.type != .file || !parser.is_test_file(input.source) {
		return .normal
	}
	if !parser.is_test_source(tokens) {
		return error('${input.source}: a `${parser.c_test_file_suffix}` file must not contain `fn main`')
	}
	is_script := input.source.ends_with(parser.c_script_test_file_suffix)
	has_test_fns := parser.has_test_fns(tokens)
	if is_script && has_test_fns {
		return error('${input.source}: a `${parser.c_script_test_file_suffix}` file must not contain `test_` fns')
	}
	if !is_script && !has_test_fns {
		return error('${input.source}: a `${parser.c_test_file_suffix}` file without `test_` fns must be named `*${parser.c_script_test_file_suffix}`')
	}
	return .test
}
