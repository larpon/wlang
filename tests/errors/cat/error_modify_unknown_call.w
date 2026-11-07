fn f(v $T) bool
$modify {
	ti := $typeof(T)
	return ti.no_such_method('int')
} {
	return true
}

fn main() {
	println(f('x'))
}
