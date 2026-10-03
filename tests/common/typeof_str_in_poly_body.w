fn probe(v $T) string {
	ti := $typeof(T)
	return '${ti.kind.str()} ${ti.name} ${ti.size}'
}

fn main() {
	assert probe(42) == '.primitive int 4'
	assert probe('x') == '.string string 16'
	println(probe(42))
	println(probe('x'))
}
