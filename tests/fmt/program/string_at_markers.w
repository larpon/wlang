// w:fmt off
$import mem

n :: 42

fn take(a mem.Allocator) string {
	x := 4
	t := 'm${x}'@temp
	c := 'k${n}'@comptime
	e := 'e${x}'@error
	l := 'plain'@(context.@allocator)
	println(t)
	println(c)
	println(e)
	println(l)
	return 'o${x}o'@(a)
}
