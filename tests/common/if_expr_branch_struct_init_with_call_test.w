struct Num {
	digits []u64
	v      int
}

zero_num :: Num{}

fn (a Num) abs() Num {
	return if a.v == 0 {
		zero_num
	} else {
		Num{
			digits: a.digits.clone()
			v:      1
		}
	}
}

fn test_if_expr_branch_struct_init_with_call() {
	n := Num{
		digits: [u64(4)]
		v:      3
	}
	assert n.abs().v == 1
	assert n.abs().digits == [u64(4)]
	assert zero_num.abs().v == 0
}
