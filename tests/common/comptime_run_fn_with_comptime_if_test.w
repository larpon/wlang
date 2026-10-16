fn os_branch() int {
	$if @os.windows {
		return 1
	} $else {
		return 3
	}
}

fn define_branch() int {
	$if @d.comptime_run_if_probe {
		return 1
	} $else {
		return 3
	}
}

fn assigned() int {
	v := 0
	$if @d.comptime_run_if_probe {
		v = 1
	} $else {
		v = 3
	}
	return v
}

fn nested() int {
	$if @d.comptime_run_if_probe {
		return 1
	} $else {
		$if @d.comptime_run_if_probe_two {
			return 2
		} $else {
			return 5
		}
	}
}

fn sized() int {
	return $sizeof(int)
}

fn if_expr() int {
	v :: $if @d.comptime_run_if_probe { 1 } $else { 7 }
	return v
}

ct_os :: $run os_branch()
ct_define :: $run define_branch()
ct_assigned :: $run assigned()
ct_nested :: $run nested()
ct_sized :: $run sized()
ct_if_expr :: $run if_expr()

fn test_comptime_run_fn_with_comptime_if() {
	assert ct_os == os_branch()
	assert ct_define == 3
	assert ct_assigned == 3
	assert ct_nested == 5
	assert ct_sized == $sizeof(int)
	assert ct_if_expr == 7

	assert define_branch() == 3
	assert assigned() == 3
	assert nested() == 5
	assert if_expr() == 7
}
