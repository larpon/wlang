fn probe(v $T) string
$modify {
	ti := $typeof(T)
	if ti.name.starts_with('&') {
		$error('probe: `T` must not be a reference type')
		return false
	}
	return true
} {
	bt := $typeof(T)
	return bt.name
}

fn main() {
	x := 42
	px := &x
	println(probe(px))
}
