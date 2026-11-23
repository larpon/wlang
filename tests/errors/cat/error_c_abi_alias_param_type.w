@[c_abi]
alias StrFn = fn (s string) int

fn main() {
	f := StrFn(nil)
	_ = f
}
