struct Struct {
  f1 int
  f2 &u8
}

s := Struct{}
println(s)
assert s.f1 == 0
assert s.f2 == nil
