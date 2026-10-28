// w:fmt off
// Constant out-of-bounds write on a fixed-size array is a compile error.
fn elements() u8 {
	return 4
}
ne :: $run elements()

fn main() {
	fa := [ne + 1]int{}
	fa[10] = 60
}
