import w
import w.ast
import w.cat
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.vm

fn finalized_program(path string) !(ast.AST, &Facts) {
	wtrace := w.make_trace(.compile_time, 1)
	mut facts := Facts.new()
	env := w.BuildEnv{}
	facts.env = &env
	mut acat := cat.make(facts: facts, wtrace: wtrace)
	input := w.Input{
		source: path
		type:   .file
	}
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!
	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	acat.pre_parse(tokens, cat.PreParseConfig{ include_builtin: true })!
	mut p := parser.make(wtrace: wtrace, tokens: tokens, buffer: input_u8.buffer_u8, facts: facts)
	mut code_ast := p.parse()!
	acat.finalize(mut code_ast, cat.FinalizeConfig{})!
	assert !code_ast.has_errors()
	return code_ast, facts
}

fn compile_filtered(code_ast ast.AST, facts &Facts, mut filter vm.CompileFilter) bool {
	mut c := vm.make_compiler(vm.CompilerConfig{
		wtrace:         w.make_trace(.compile_time, 1)
		facts:          unsafe { facts }
		memory:         &vm.Memory{}
		mode:           .comptime
		compile_filter: filter
	})
	c.init(.script)
	c.compile(code_ast) or { panic(err) }
	return filter.missed
}

fn test_compile_filter_detects_a_skipped_fn_the_program_loads() {
	code_ast, facts := finalized_program('tests/common/comptime_run_module_reach_test.w')!

	mut none_kept := vm.CompileFilter{}
	assert compile_filtered(code_ast, facts, mut none_kept)
	assert none_kept.skipped.len > 0

	mut all_kept := vm.CompileFilter{}
	for alias, mod_ast in facts.modules {
		for sid in mod_ast.body {
			all_kept.decls[alias][u32(sid)] = true
		}
	}
	assert !compile_filtered(code_ast, facts, mut all_kept)
	assert all_kept.skipped.len == 0
}
