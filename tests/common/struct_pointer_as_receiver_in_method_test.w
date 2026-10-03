struct St {
	f1 u8 = 1
}

fn (s &St) increment() {
	s.f1++
}

fn test_struct_pointer_as_receiver_in_method() {
	s := St{}
	s.increment()
	assert s.f1 == 2
	println(s.f1)
}
