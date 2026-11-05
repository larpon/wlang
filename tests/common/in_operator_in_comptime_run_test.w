c_names :[3]string: ['a', 'b', 'c']

fn probe(s string) bool {
	a := ['x', 'y']
	m := #[string]int{}
	m['q'] = 1
	r :: (s in c_names) && ('y' in a) && ('q' in m) && (s !in a)
	a.free()
	m.free()
	return r
}

c_at_comptime :: $run probe('b')
c_not_at_comptime :: $run probe('z')

fn test_in_operator_in_comptime_run() {
	assert c_at_comptime
	assert !c_not_at_comptime
	assert probe('b')
	assert !probe('z')
	println('ok')
}
