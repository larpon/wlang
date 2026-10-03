union Union {
	f1 int
}

fn (u Union) double() int {
	return u.f1 + u.f1
}

fn (u Union) quadruple() int {
	return u.double() + u.double()
}

fn test_union_instance_method_call_in_method_in_main() {
	u :: Union{f1: 10}
	result :: u.quadruple()
	assert result == 40
}
