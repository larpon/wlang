struct St {
  f1 u8 = 1
}

fn (s &St) increment() {
  s.f1++
}

fn main() {
  s := St{}
  s.increment()
	assert s.f1 == 2
	println(s.f1)
}
