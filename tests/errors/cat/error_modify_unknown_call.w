fn f(v $T) bool
$modify {
	ti := $typeof(T)
	return ti.is_array_of('int')
} {
	return true
}

fn main() {
	println(f('x'))
}
