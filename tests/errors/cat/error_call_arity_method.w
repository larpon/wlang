struct Tk {
	v int
}

fn (t Tk) put(x int) {
	println(t.v + x)
}

fn main() {
	t := Tk{v: 1}
	t.put()
}
