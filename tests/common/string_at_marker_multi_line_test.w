// A postfix `@` marker directly after a string literal that spans several lines.

fn test_multi_line_literal_with_marker() {
	s := 'a
b'@temp
	assert s == 'a\nb'
}

fn test_multi_line_interpolation_with_marker() {
	x := 1.5
	s := '
value = ${x:.3f}'@temp
	assert s == '\nvalue = 1.500'
	t := '${x}
next'@(context.@allocator)
	assert t == '1.5\nnext'
	context.@allocator.free(t.str)
}
