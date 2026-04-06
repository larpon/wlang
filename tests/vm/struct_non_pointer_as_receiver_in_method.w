struct St {
  f1 u8 = 1
}

fn (s St) increment() {
  s.f1++ // only modifies a local stack scope copy
}

fn main() {
  s := St{}
  s.increment()
	assert s.f1 == 1
	println(s.f1)
}
