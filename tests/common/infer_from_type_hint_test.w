struct Arr {
	cap int = 0
}

fn (a Arr) get_cap() int {
	result :i64= if a.cap > 0 { a.cap } else { 2 }
	return int(result)
}

fn test_infer_from_type_hint() {
	ar :: Arr{}
	assert ar.get_cap() == 2
	ar2 :: Arr{cap: 10}
	assert ar2.get_cap() == 10
}
