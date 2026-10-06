struct Struct {
	f1 int
}

fn (s Struct) m2() int {
	return s.m1()
}

fn (s Struct) m1() int {
	return 42
}

fn test_struct_instance_method_call_in_method_in_main_out_of_order() {
	st := Struct{}
	st.f1 = 1
	assert st.f1 == 1
	assert st.m2() == 42
}
