// Script-mode form of `compile_time_if_else_nested_if_at_tail_with_main_test.w`.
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

v := pick(10)
println(v)
assert v == expected
