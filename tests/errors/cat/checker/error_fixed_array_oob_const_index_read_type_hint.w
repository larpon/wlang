// Constant out-of-bounds read on a fixed-size array is a compile error.
fn main() {
	fa :[5]int: [1, 2, 3, 4, 5]
	assert fa[5] == 6
}
