struct Struct {
  f1 int
  f2 string
  f3 f64
}

fn (s Struct) add_to_f1(i int) {
  return s.f1 + i // Should error, returning from void
}

ins := Struct{}
ins.add_to_f1(1)
println('Added 1 more')
assert ins.f1 == 1
ins.add_to_f1(1)
println('Added 1 more')
assert ins.f1 == 2
println(ins)
