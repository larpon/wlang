// w:fmt off
// Constant out-of-bounds read on a fixed-size array is a compile error.
fn elements() u8 {
	return 4
}
ne :: $run elements()

fn main() {
	fa := [ne + 1]int{}
	assert fa[12] == 60
}
