struct Box.<$T> {
	v $T
}

struct Pair.<$K, $V> {
	k $K
	v $V
}

fn comp() int {
	b :: Box.<Box.<int>>{v: Box.<int>{v: 3}}
	p :: Pair.<int, i64>{k: 2, v: i64(5)}
	f :: Box.<f64>{v: 2.5} // instantiated *only* at comptime
	return b.v.v + p.k + int(p.v) + int(f.v * 2.0)
}

c :: $run comp()

fn test_comptime_run_poly_type() {
	assert c == 15
	s :: Box.<string>{v: 'hi'} // instantiated *only* at runtime
	assert s.v.len == 2
	r :: Box.<int>{v: 4}
	assert r.v == 4
}
