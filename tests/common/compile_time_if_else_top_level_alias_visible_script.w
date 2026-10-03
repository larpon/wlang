// Script-mode form of `compile_time_if_else_top_level_alias_visible_test.w`.
$if @os.linux {
	alias MyInt = int
} $else {
	alias MyInt = i64
}

x :: MyInt(42)
println(x)
assert x == 42
