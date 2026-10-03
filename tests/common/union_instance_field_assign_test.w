union Union {
	f1 int
}

fn (u Union) m1() int {
	return 42
}

fn test_union_instance_field_assign() {
	u :: Union{}
	u.f1 = 99
	assert u.f1 == 99
}
