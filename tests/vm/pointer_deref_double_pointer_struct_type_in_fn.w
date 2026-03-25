struct MyStruct {}

fn set_ptr(out &&MyStruct) {
	assert out != nil
}

fn main() {
	s :&MyStruct: nil
	assert s == nil
	set_ptr(&s)
}
