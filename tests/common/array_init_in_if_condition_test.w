struct Bag {
	items []int
}

fn test_array_init_in_if_condition() {
	n := 2
	if [1, 2].len == n {
		println('cond')
	}
	if n == 0 {
		println('zero')
	} else if [1, 2, 3].len == 3 {
		println('else if cond')
	}
	x := if [4, 5].len == n { 'expr' } else { 'no' }
	assert x == 'expr'
	match n {
		[9].len {
			assert false
		}
		[8, 7].len { println('match arm') }
		else {
			assert false
		}
	}

	if Bag{items: [1]}.items.len == 1 {
		println('struct init cond')
	}
}
