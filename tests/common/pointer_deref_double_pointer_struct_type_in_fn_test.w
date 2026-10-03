struct MyStruct {}

fn set_ptr(out &&MyStruct) {
	assert out != nil
}

fn test_pointer_deref_double_pointer_struct_type_in_fn() {
	s :&MyStruct: nil
	assert s == nil
	set_ptr(&s)
}
