struct Struct {
  f1 int
  f2 string
  f3 f64
}

fn (s Struct) add_to_f1(i int) {
  s.f1 += i
}

ins := Struct{}
assert ins.f1 == 0
ins.add_to_f1(1)
assert ins.f1 == 1
ins.add_to_f1(41)
assert ins.f1 == 42
println(ins)
