// Script-mode form of `compile_time_if_else_same_named_fn_with_main_test.w`.
$if @os.windows {
	fn pick() int {
		return 1
	}
} $else {
	fn pick() int {
		return 42
	}
}

v := pick()
println(v)
assert v == 42
