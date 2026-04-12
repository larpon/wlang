union Union {
	f1 int
	f2 int
}

fn main() {
	u :: Union{ f1: 42 }
	println(u.f1)
	println(u.f2)
	u.f2 = 99
	println(u.f1)
	println(u.f2)
}
