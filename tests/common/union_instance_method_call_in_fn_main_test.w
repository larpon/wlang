union Union {
	f1 int
}

fn (u Union) get_value() int {
	return u.f1
}

fn test_union_instance_method_call_in_fn_main() {
	u :: Union{f1: 42}
	result :: u.get_value()
	assert result == 42
}
