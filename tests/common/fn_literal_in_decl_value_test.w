struct FnFieldCase {
	file  string
	value fn () int = nil
}

struct FnFieldPair {
	first  fn () int = nil
	second fn () int = nil
}

fn test_fn_literals_in_array_literal_are_distinct() {
	cases := [
		FnFieldCase{file: 'x.w', value: fn() int {
		return 1
	}},
		FnFieldCase{file: 'y.w', value: fn() int {
		return 2
	}},
	]
	assert cases[0].value() == 1
	assert cases[1].value() == 2
}

fn test_fn_literals_in_struct_init_are_distinct() {
	pair := FnFieldPair{
		first:  fn() int {
			return 1
		}
		second: fn() int {
			return 2
		}
	}
	assert pair.first() == 1
	assert pair.second() == 2
}

fn test_fn_literal_decl_value() {
	value := fn() int {
		return 3
	}
	assert value() == 3
}
