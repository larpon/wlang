$import term

fn test_module_fn_as_value_arg() {
	s := term.colorize(term.gray, 'x', context.temp_allocator)
	assert s.len > 0
}

fn test_module_fn_as_value_decl() {
	f := term.bold
	s := f('y', context.temp_allocator)
	assert term.strip_ansi(s, context.temp_allocator) == 'y'
}
