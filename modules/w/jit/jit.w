// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.ast
$import w.facts
$import w.ir
$import w.types

$load './asm.w'
$load './codegen.w'
$load './win64.w'
$load './arm32.w'
$load './arm64.w'
$load './regalloc.w'
$load './runtime.w'

@[params]
pub struct RunConfig {
	allocator mem.Allocator
}

// run compiles the program `code_ast` to native machine code and runs it.
pub fn run(code_ast &ast.Ast, code_facts &facts.Facts, config RunConfig) ! {
	al := __pick_allocator(config.allocator, context.@allocator)
	p := compile_program(code_ast, code_facts, 0, al)!
	defer {
		p.free()
	}
	p.call_entry()!
}

// run_comptime compiles and runs the compile time program `code_ast`. It returns the result of type `tid` in native layout.
// NOTE: program memory is not freed, allowing the result to point into the memory.
pub fn run_comptime(code_ast &ast.Ast, code_facts &facts.Facts, tid types.TypeId, config RunConfig) !&u8 {
	al := __pick_allocator(config.allocator, context.@allocator)
	p := compile_program(code_ast, code_facts, tid, al)!
	p.call_entry()!
	result := &u8(al.alloc(u64(if p.result_size < 8 { 8 } else { p.result_size })))
	mem.memcpy(result, &u8(u64(p.globals) + u64(p.result_off)), isize(p.result_size))
	return result
}

// compile_program compiles the program `code_ast`, or a compile time program if `comptime_tid` is set. `al` allocates the program memory.
// NOTE: The compiler use a memory arena that is freed *before* the program runs.
fn compile_program(code_ast &ast.Ast, code_facts &facts.Facts, comptime_tid types.TypeId, al mem.Allocator) !Program {
	$if !@arch.amd64 && !@arch.arm32 && !@arch.arm64 {
		return error('the `jit` backend needs an amd64, arm32 or arm64 host'@error)
	} $else $if @arch.arm64 && !@os.linux && !@os.macos {
		return error('the `jit` backend on arm64 needs a Linux or macOS host'@error)
	} $else {
		return compile_on_host(code_ast, code_facts, comptime_tid, al)
	}
}

fn compile_on_host(code_ast &ast.Ast, code_facts &facts.Facts, comptime_tid types.TypeId, al mem.Allocator) !Program {
	ar := mem.make_arena(grow: true, allocator: al)
	p := Program{}
	msg := ''
	push_context {
		context.@allocator = ar.allocator()
		g := ir.new_irgen(code_ast, code_facts, ar.allocator())
		g.rt_al = al
		g.backend = 'jit'
		g.resolve_extern = resolve_extern
		g.make_stub = new_stub
		g.free_stub = free_stub
		// the stubs need their globals before the size of the globals is known
		stub_next_off(g)
		stub_base_off(g)
		if comptime_tid > 0 {
			g.is_comptime = true
			g.comptime_tid = g.resolver.resolve_type(comptime_tid)
			g.comptime_off = g.global_offset('__jit_comptime_result', g.comptime_tid)
		}
		p = compile(g) or {
			msg = err.msg().clone(al)
			Program{}
		}
		if comptime_tid > 0 && msg == '' {
			p.result_off = g.comptime_off
			p.result_size = g.size_of(g.comptime_tid)
		}
	}
	ar.free()
	if msg != '' {
		return error(msg)
	}
	return p
}
