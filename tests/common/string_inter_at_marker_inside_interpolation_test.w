$import mem

fn id(s string) string {
	return s
}

fn test_marker_inside_interpolation() {
	assert '<${id('x'@temp)}>'@temp == '<x>'
	assert '<${id("x"@temp)}>'@temp == '<x>'
	assert '<${id('${1}'@temp)}>'@temp == '<1>'
	a := mem.default_allocator()
	s := id('y'@(a))
	assert '<${id('y'@(a))}|${s}>'@temp == '<y|y>'
	a.free(s.str)
}
