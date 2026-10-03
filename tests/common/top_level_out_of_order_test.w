fn (s Struct) m2() int {
	return s.m1()
}

fn f1() int {
	return f2()
}

fn (s Struct) m1() int {
	return 42
}

fn test_top_level_out_of_order() {
	st :: Struct{}
	st.f1 = 1
	assert st.f1 == 1
	assert st.m2() == 42
	assert tl_a > 0
	println('Ran, order is OK')
}

struct Struct {
	f1 int
}

tl_a :: tl_c

fn f2() int {
	return 2
}

tl_c :: 42
