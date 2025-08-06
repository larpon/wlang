struct Struct {
  f1 int
  f2 string
  f3 f64
}

ins := Struct{}
ins.f1 = 41 - 1
assert ins.f1 == 40
ins.f2 = '42'
assert ins.f2 == '42'
ins.f3 = 42.0
assert ins.f3 == 42.0
ins.f1 = 42
assert ins.f1 == 42
println(ins)
