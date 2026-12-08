$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w
$import w.bytecode.compiler
$import w.bytecode.vm
$import w.code

c_arena_cap :: u64(256 * 1024 * 1024)

c_program_path :: '${@code.dir}/comptime_run_module_reach_test.w'

// compile_filtered compiles the finalized program of `compiled` with `filter`.
// compile_filtered returns `true` if the program reads a module fn `filter` skipped.
fn compile_filtered(compiled &code.CompileRetRes, filter &compiler.CompileFilter, a mem.Allocator) bool {
	memory :: vm.new_memory(compiled.types_reg, a)
	c := compiler.make(compiler.Config{
		wtrace:         w.make_trace(.compile_time, 1)
		facts:          compiled.facts
		memory:         memory
		mode:           .comptime
		compile_filter: filter
		types_reg:      compiled.types_reg
		allocator:      a
	})
	c.init(.script)
	c.compile(compiled.code_ast) or { panic(err.msg()) }
	c.shutdown()
	return filter.missed
}

fn test_compile_filter_detects_a_skipped_fn_the_program_loads() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	compiled := code.compile(input: w.Input{source: c_program_path, type: .file}, allocator: a) or {
		panic('compile of `${c_program_path}` failed: ${err.msg()}')
	}

	// `code.compile` clears the `env` it compiled with
	env := w.BuildEnv{
		backend: .vm
	}
	compiled.facts.env = &env
	defer {
		compiled.facts.env = nil
	}

	none_kept := &compiler.CompileFilter{
		decls:      #[string][]bool{@allocator: a}
		skipped:    #[int]bool{@allocator: a}
		@allocator: a
	}
	assert compile_filtered(&compiled, none_kept, a)
	assert none_kept.skipped.len > 0

	all_kept := &compiler.CompileFilter{
		decls:      #[string][]bool{@allocator: a}
		skipped:    #[int]bool{@allocator: a}
		@allocator: a
	}
	for mod_alias, mod in compiled.facts.modules {
		kept := []bool{@allocator: a}
		for sid in mod.code_ast.body {
			for kept.len <= int(sid) {
				kept << false
			}
			kept[sid] = true
		}
		all_kept.decls[mod_alias] = kept
	}
	assert !compile_filtered(&compiled, all_kept, a)
	assert all_kept.skipped.len == 0
}
