fn sum(xs $T) int
$modify {
	ti := $typeof(T)
	if !ti.is_array_of('int') {
		$error('sum requires `[]int`')
		return false
	}
	return true
} {
	s := 0
	for x in xs {
		s += x
	}
	return s
}

fn main() {
	println(sum([1, 2]))
	println(sum('x'))
}
