fn show(name string, n int) {
	println('${name} = ${n} (${name.len})')
}

fn twice(v $T) $T
$modify {
	return $typeof(T).kind == .primitive
} {
	return v + v
}

fn main() {
	n := twice(21)
	show('answer', n)
	assert n == 42
}
