fn sum(xs []$T) $T
$modify {
	ti := $typeof(T)
	if ti.kind != .primitive {
		$error('sum requires a primitive element type')
		return false
	}
	return true
} {
	return xs[0]
}

fn main() {
	xs := ['a', 'b']
	s := sum(xs)
	println(s)
}
