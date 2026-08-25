$import mem
$import strconv

fn f(strconv string, a mem.Allocator) string {
	return strconv.clone(a)
}

fn main() {
	a :: mem.default_allocator()
	s :: f('hi', a)
	println(s)
}
