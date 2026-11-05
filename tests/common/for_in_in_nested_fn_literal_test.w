struct LoopRunner {
	run fn () int = nil
}

fn call_it(f fn () int) int {
	return f()
}

fn test_for_in_in_fn_literal_call_arg() {
	sum :: call_it(fn() int {
		total := 0
		for _, n in [3]int{1, 2, 3} {
			total += n
		}
		return total
	})
	assert sum == 6
}

fn test_for_in_in_fn_literal_struct_field() {
	r := LoopRunner{
		run: fn() int {
			total := 0
			for _, s in [2]string{'a', 'bb'} {
				total += int(s.len)
			}
			return total
		}
	}
	assert r.run() == 3
}

fn test_for_in_in_fn_literal_array_elem() {
	runners :: [
		LoopRunner{run: fn() int {
		total := 0
		for _, n in [2]int{10, 20} {
			total += n
		}
		return total
	}},
	]
	assert runners[0].run() == 30
}
