@[c_abi]
alias AbsFn = fn (x int) int

fn w_abs(x int) int {
	return if x < 0 { -x } else { x }
}

fn main() {
	f := AbsFn(nil)
	f = w_abs
	println(f(-1))
}
