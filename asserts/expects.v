// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module asserts

import w
import w.vm
import w.code
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.bytecode as bc
import w.errors

pub fn user_globals_offset(chunk bc.Chunk) u8 {
	mut i := builtin_end_offset(chunk)
	for i < chunk.code.len {
		op := bc.OpCode.from(chunk.code[i]) or {
			i++
			continue
		}
		if op == .set_global {
			return chunk.code[i + 2]
		}
		i += 1 + bc.Chunk.instruction_operands(op)
	}
	panic('(${@FILE_LINE}) ${@FN} found no `set_global` after .builtin_end')
}

pub fn expect_scope_string(tests map[string]string) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for code_snippet, v in tests {
		input := w.Input{
			source: code_snippet
			type:   .code
		}

		wtrace := w.make_trace(.compile_time, 1)
		mut facts := Facts.new()
		input_id := facts.register_input(input)
		input_u8 := input.to(.buffer_u8)!

		$if dump_source ? {
			eprintln('> expect parsed source code:')
			input.dump()
		}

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

		mut p := parser.make(
			wtrace: wtrace
			tokens: tokens
			buffer: l.buffer
			facts:  facts
		)

		code_ast := p.parse()!
		$if dump_ast ? {
			eprintln('> expect parsed code AST:')
			code_ast.dump()
		}
		if p.errors.len > 0 {
			mut w_errors := ''
			for error in p.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}
		assert code_ast.scope_string() == v, 'for `${code_snippet}`'
	}
}

fn compile_code_to_vm_closure(source_code string, name string) !bc.Closure {
	input := w.Input{
		source: source_code
		type:   .code
	}
	mut closure, _, _ := code.compile(code.Config{ input: input })!
	closure.fun.name = name
	return closure
}

@[params]
pub struct CompileCodeOptions {
pub:
	enable_backtrace bool
}

fn compile_code(source_code string, opts CompileCodeOptions) !(vm.VM, bc.Closure, &Facts) {
	input := w.Input{
		source: source_code
		type:   .code
	}

	mut closure, facts, memory := code.compile(code.Config{
		input:     input
		vm_config: vm.Config{
			enable_backtrace: opts.enable_backtrace
		}
	})!
	mut v := vm.make(
		wtrace:                     w.make_trace(.run_time, 1)
		std:                        w.Std.err
		leave_stack_on_last_return: true
		enable_backtrace:           opts.enable_backtrace
		facts:                      facts
		memory:                     memory
	)

	return v, closure, facts
}

fn call_and_run(mut v vm.VM, closure bc.Closure, facts &Facts) !vm.Result {
	res := v.run(closure)!
	if res != .ok || v.errors.len > 0 {
		mut w_errors := ''
		for error in v.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	return res
}

@[params]
pub struct InterpretCodeConfig {
pub:
	std w.Std = w.Std.err
}

// interpret_code_to_string runs `source` and returns the string version the result value.
// TODO: this function is 99% the same as `interpret_code` maybe solve by introduce some sort of "ExportedVMResult"
// return type or something that can live on in the "outside world"...
pub fn interpret_code_to_string(source string, config InterpretCodeConfig) !string {
	input := w.Input{
		source: source
		type:   .code
	}
	defer {
		unsafe { input.free() }
	}
	r, mut v, facts := code.interpret(
		vm_config: vm.Config{
			std: config.std
		}
		input:     input
	) or { return error('code interpret failed: ${err.msg()}') }
	defer {
		unsafe { facts.free() }
	}
	if v.errors.len > 0 {
		mut w_errors := ''
		for e in v.errors {
			w_errors += e.text + '\n'
		}
		return error(w_errors.trim_space())
	}
	if r != .ok {
		return error('interpretation of code did not run OK, it returned ${r}')
	}
	return v.format_value(v.stack_last_popped())
}

// interpret_code runs W source code through the full W pipeline and returns the last value popped from the VM stack.
// interpret_code is used primarily for test output so it prints to STDERR per default, to minimize noise in tests.
pub fn interpret_code(source string, config InterpretCodeConfig) !bc.Value {
	input := w.Input{
		source: source
		type:   .code
	}
	defer { unsafe { input.free() } }
	r, v, facts := code.interpret(
		vm_config: vm.Config{
			std: config.std
		}
		input:     input
	) or { return error('code interpret failed: ${err.msg()}') }
	defer {
		unsafe {
			// TODO: v.shutdown(facts: facts) // needs Value.clone() see below
			facts.free()
		}
	}
	if v.errors.len > 0 {
		mut w_errors := ''
		for error in v.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim_space())
	}
	if r != .ok {
		return error('code interpret did not run OK, it returned ${r}')
	}
	// TODO: make config param options for setting when we explicitly want a clone:
	// `wstring_to_vstring` returns a V string, that currently piggy-backs on the W strings struct's memory owned by the
	// VM's Memory (for speed reasons) which is freed on `VM.shutdown()` if compiled with (`-gc none`).
	// The cloning should only occur for shit cases like this...
	return v.stack_last_popped() // TODO: .clone() - is it even an issue here?!?
}

// op_names returns `chunk` opcode names in sequence from byte `from`.
pub fn op_names(chunk bc.Chunk, from int) []string {
	mut names := []string{}
	mut ip := from
	for ip < chunk.code.len {
		op := bc.OpCode.from(chunk.code[ip]) or { break }
		names << '${op}'
		ip += bc.Chunk.instruction_size(op)
	}
	return names
}

// builtin_end_offset returns the byte index right after `OpCode.builtin_end` if found, 0 otherwise.
// NOTE: The returned index should be the first byte *after* the injected builtin/module code
pub fn builtin_end_offset(chunk bc.Chunk) int {
	for i := 0; i < chunk.code.len; i++ {
		op := bc.OpCode.from(chunk.code[i]) or { continue }
		if op == .builtin_end {
			return i + bc.Chunk.instruction_size(.builtin_end)
		}
		i += bc.Chunk.instruction_operands(op)
	}
	return 0
}

// context_init_offset returns the byte index after `OpCode.context_init_end` if found. 0 otherwise.
// NOTE: The index returned should be the first byte of user code.
pub fn context_init_offset(chunk bc.Chunk) int {
	for i := 0; i < chunk.code.len; i++ {
		op := bc.OpCode.from(chunk.code[i]) or { continue }
		if op == .context_init_end {
			return i + bc.Chunk.instruction_size(.context_init_end)
		}
		i += bc.Chunk.instruction_operands(op)
	}
	return 0
}

// context_init_constants_count returns the byte index at where constants start if found. 0 otherwise.
pub fn context_init_constants_count(chunk bc.Chunk) int {
	end := context_init_offset(chunk)
	if end == 0 {
		return 0
	}
	mut max_idx := -1
	for i := 0; i < end; i++ {
		op := bc.OpCode.from(chunk.code[i]) or { continue }
		// Both `constant` and `closure` has a u32 constant-pool index at offset+1.
		if op in [.constant, .closure]! {
			b0 := u32(chunk.code[i + 1])
			b1 := u32(chunk.code[i + 2])
			b2 := u32(chunk.code[i + 3])
			b3 := u32(chunk.code[i + 4])
			idx := int((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
			if idx > max_idx {
				max_idx = idx
			}
		}
		i += bc.Chunk.instruction_operands(op)
	}
	return max_idx + 1
}
