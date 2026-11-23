@[c_abi]
alias AbsFn = fn (x int) int

fn w_abs(x int) int {
	return if x < 0 { -x } else { x }
}

fn main() {
	f := AbsFn(w_abs)
	println(f(-1))
}
