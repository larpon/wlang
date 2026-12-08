// NOTE: chunk_test_helpers.w is meant to help test the integrity of compiled VM bytecode
$import mem
$import w
$import w.bytecode
$import w.bytecode.vm
$import w.code
$import w.errors

struct CompiledProgram {
	compiled code.CompileRetRes
	vm       vm.VM
}

fn compile_program(source string, a mem.Allocator) &CompiledProgram {
	compiled :: code.compile(input: w.Input{source: source, type: .code}, allocator: a) or {
		panic('compile of `${source}` failed: ${err.msg()}')
	}
	return &CompiledProgram{
		compiled:   compiled
		vm:         vm.make(
			wtrace:                     w.make_trace(.run_time, 1)

			// std:                        w.Std.err
			leave_stack_on_last_return: true
			facts:                      compiled.facts
			memory:                     compiled.memory
			types_reg:                  compiled.types_reg
			allocator:                  a
		)
		@allocator: a
	}
}

fn (p &CompiledProgram) chunk() &bytecode.Chunk {
	return &p.compiled.closure.fun.chunk
}

fn (p &CompiledProgram) run() {
	res :: p.vm.run(p.compiled.closure) or { panic('run failed: ${err.msg()}') }
	if res != .ok || p.vm.errors.len > 0 {
		a := context.temp_allocator
		msg := ''
		for werr in p.vm.errors {
			pretty :: errors.pretty(p.compiled.facts, werr, false, a)
			msg = '${msg}${pretty}\n'@(a)
		}
		panic('run did not succeed (${res}): ${msg}')
	}
}

fn (p &CompiledProgram) free() {
	p.vm.shutdown(memory: false)
	p.compiled.free()
}

// is_program returns `true` if `v` is the compiled `<program>` closure.
fn (p &CompiledProgram) is_program(v bytecode.Value) bool {
	program := p.vm.closure_value(p.compiled.closure)
	return bytecode.value_eq(&v, &program)
}

// is_closure_of returns `true` if `v` is a closure of `f`.
fn (p &CompiledProgram) is_closure_of(v bytecode.Value, f &bytecode.Fn) bool {
	closure := p.vm.closure_value(bytecode.Closure{
		fun: *f
	})
	return bytecode.value_eq(&v, &closure)
}

// last_popped returns the last value the VM pops running `source`, a primitive or `nil`.
fn last_popped(source string, a mem.Allocator) bytecode.Value {
	cpres := compile_program(source, a)
	cpres.run()
	v :: cpres.vm.stack_last_popped()
	cpres.free()
	return v
}

// is_value returns `true` if `v` is the value of `x`.
fn is_value(v bytecode.Value, x $T) bool {
	x_val := bytecode.value_of(x)
	return bytecode.value_eq(&v, &x_val)
}

// ops returns the opcodes in `chunk` from byte offset `from`.
fn ops(chunk &bytecode.Chunk, from int, a mem.Allocator) []bytecode.OpCode {
	res := []bytecode.OpCode{@allocator: a}
	i := from
	for i < chunk.code.len {
		op := bytecode.OpCode(chunk.code[i])
		res << op
		i += bytecode.instruction_size(op)
	}
	return res
}

// builtin_end_offset returns the byte index after `OpCode.builtin_end`, or `0`.
fn builtin_end_offset(chunk &bytecode.Chunk) int {
	return chunk.offset_after(.builtin_end)
}

// context_init_offset returns the byte index after `OpCode.context_init_end` (first byte of user code), or `0`.
fn context_init_offset(chunk &bytecode.Chunk) int {
	return chunk.offset_after(.context_init_end)
}

// user_globals_offset returns the offset of the first `set_global` *after* builtin code.
fn user_globals_offset(chunk &bytecode.Chunk) u8 {
	i := builtin_end_offset(chunk)
	for i < chunk.code.len {
		op := bytecode.OpCode(chunk.code[i])
		if op == .set_global {
			return chunk.code[i + 2]
		}
		i += bytecode.instruction_size(op)
	}
	panic('no `set_global` after `builtin_end`')
}

// context_init_constants_count returns the number of constants used before user code starts, or `0`.
fn context_init_constants_count(chunk &bytecode.Chunk) int {
	end :: context_init_offset(chunk)
	max_idx := -1
	i := 0
	for i < end {
		op := bytecode.OpCode(chunk.code[i])
		if op == .constant || op == .closure {
			idx :: int(chunk.read_u32_from(i + 1))
			if idx > max_idx {
				max_idx = idx
			}
		}
		i += bytecode.instruction_size(op)
	}
	return max_idx + 1
}
