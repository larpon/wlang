$import mem

fn main() {
	x := 42
	px := &x
	q := mem.clone(px)
	println(*q)
}
