// w:fmt off
// `[4]u8{...}` is already declared `u8` so the `u8()` casts are unnecessary
fn main() {
	reds := [4]u8{u8(255), u8(80), u8(255), u8(110)}
	println(reds[0])
}
