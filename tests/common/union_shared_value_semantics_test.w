union Union {
	f1 int
	f2 int
}

fn test_union_shared_value_semantics() {
	u :: Union{f1: 42}
	assert u.f1 == 42
	assert u.f2 == 42
	u.f2 = 99
	assert u.f1 == 99
	assert u.f2 == 99
}
