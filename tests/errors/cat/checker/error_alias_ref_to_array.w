alias IntsRef = &[]int

fn main() {
	ints := [1, 2, 3]
	ir := IntsRef(&ints)
	println(ir.len)
}
