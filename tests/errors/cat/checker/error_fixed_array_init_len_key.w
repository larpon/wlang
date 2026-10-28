// w:fmt off
// Fixed-size arrays do not accept a `len:` init key (their length is the type).
fn main() {
	fa := [5]int{len: 5}
	println(fa.len)
}
