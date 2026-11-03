alias Prices = #[string]f64

fn (p &Prices) count() int {
	return p.len
}

fn main() {
	p :Prices: #[string]f64{}
	println(p.count())
}
