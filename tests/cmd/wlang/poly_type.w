struct Pair.<$K, $V> {
	key   $K
	value $V
}

fn (p Pair.<$K, $V>) show() string {
	return '${p.key}=${p.value}'
}

p := Pair.<string, int>{key: 'age', value: 42}
println(p.show())
q := Pair.<int, string>{key: 1, value: 'one'}
println(q.show())
