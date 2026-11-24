alias CountsRef = &#[string]int

fn main() {
	counts := #[string]int{}
	cr := CountsRef(&counts)
	println(cr.len)
}
