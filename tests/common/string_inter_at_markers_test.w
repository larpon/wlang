$import mem

n :: 7

fn built_via(a mem.Allocator, fd int) string {
	return 'fd: ${fd}'@(a)
}

fn test_string_inter_at_markers() {
	s :: built_via(context.@allocator, 3)
	assert s == 'fd: 3'
	context.@allocator.free(s.str)

	t :: 'n is ${n}'@temp
	assert t == 'n is 7'

	c :: 'n is ${n}'@comptime
	assert c == 'n is 7'

	e :: 'n is ${n}'@error
	assert e == 'n is 7'

	p :: 'copy'@(context.@allocator)
	assert p == 'copy'
	context.@allocator.free(p.str)

	i :: 'plain'@comptime
	assert i == 'plain'
	println('done')
}
