struct Struct {
	f1 int
}

fn (s Struct) m1() int {
	return 42
}

fn test_struct_instance_method_call_in_fn_main() {
	st :: Struct{}
	st.f1 = 1
	assert st.f1 == 1
	assert st.m1() == 42
}
