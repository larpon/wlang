val :: $if @os.linux {
	y := 40
	y + 2
} $else {
	y := 40
	y + 2
}

println(val.str())
assert val == 42
