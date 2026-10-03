struct St {
	n int
}

// call cycle: ex/1 -> prim/1 -> pcall/3 -> ex/1
fn ex(s &St) int {
	if s.n <= 0 {
		return 0
	}
	s.n = s.n - 1
	return prim(s)
}

fn prim(s &St) int {
	if s.n > 3 {
		return pcall(s, true, 7)
	}
	return ex(s)
}

fn pcall(s &St, flag bool, k int) int {
	s.n = s.n - 1
	return ex(s)
}

fn is_even(n int) bool {
	if n == 0 {
		return true
	}
	return is_odd(n - 1)
}

fn is_odd(n int) bool {
	if n == 0 {
		return false
	}
	return is_even(n - 1)
}

// method call cycle: .m_ex/0 -> .m_prim/0 -> .m_pcall/2 or .m_ex/0 -> .m_ex/0
fn (s &St) m_ex() int {
	if s.n <= 0 {
		return 0
	}
	s.n = s.n - 1
	return s.m_prim()
}

fn (s &St) m_prim() int {
	if s.n > 3 {
		return s.m_pcall(true, 7)
	}
	return s.m_ex()
}

fn (s &St) m_pcall(flag bool, k int) int {
	s.n = s.n - 1
	return s.m_ex()
}

fn test_mutual_recursion_free_fns() {
	st := St{n: 8}
	assert ex(&st) == 0
	assert is_even(10)
	assert is_odd(7)
	assert !is_even(3)
	mst := St{n: 8}
	assert mst.m_ex() == 0
	println('ok')
}
