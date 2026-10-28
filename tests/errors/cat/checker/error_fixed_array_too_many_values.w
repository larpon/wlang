// w:fmt off
// Initializer value count must not exceed the fixed size, even when the size
// is determined at compile time via Deferred (`$run`).
fn elements() u8 {
	return 2
}
ne :: $run elements()

fn (fs [ne]int) make_too_many() [ne]int {
	return [ne]int{1, 2, 3}
}

fn main() {
	a := [ne]int{}
	_ := a.make_too_many()
}
