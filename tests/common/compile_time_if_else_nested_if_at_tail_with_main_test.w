// All branches of the outer `$if` end with a nested `$if` whose own
// branches produce anonymous fns. The outer `pick`'s type must be
// pre-registered at parse time by recursing into the nested `$if`.
expected :: $if @os.linux { 11 } $else { 14 }

pick :: $if @os.linux {
	$if @os.linux {
		fn(n int) int {
			return n + 1
		}
	} $else {
		fn(n int) int {
			return n + 2
		}
	}
} $else {
	$if @os.linux {
		fn(n int) int {
			return n + 3
		}
	} $else {
		fn(n int) int {
			return n + 4
		}
	}
}

fn test_compile_time_if_else_nested_if_at_tail_with_main() {
	v := pick(10)
	println(v)
	assert v == expected
}
