// w:fmt off
// Fixed-size arrays do not accept a `cap:` init key (their length is the type).
fn main() {
	fa := [5]int{cap: 5}
	println(fa.len)
}
