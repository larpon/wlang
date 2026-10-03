struct St {
	v int
}

fn (s &St) get(ok bool) !int {
	if ok {
		return s.v
	}
	return error('nope')
}

fn wrap(s St) !int {
	n := s.get(true)!
	return n + 1
}

fn test_method_ref_receiver_result_or() {
	s := St{v: 5}
	a := s.get(true) or { panic(err.msg()) }
	assert a == 5
	b := s.get(false) or { -1 }
	assert b == -1
	c := wrap(s) or { -1 }
	assert c == 6
	println('ok')
}
