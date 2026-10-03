struct Foo {}

fn test_pointer_deref_typed_nil_assign() {
	f :&Foo: nil
	assert f == nil
	g :&int: nil
	assert g == nil
}
