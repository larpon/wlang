struct Struct {
  f1 int
  f2 string
  f3 f64
}

fn (s Struct) add(i int) Struct {
  s.f1 += i
  return s
}

fn (s Struct) addf(i f64) Struct {
  s.f3 += i
  return s
}


ins := Struct{}
ins.add(1).addf(41).add(41).addf(1)
assert ins.f1 == 42
assert ins.f3 == 42.0
println(ins)
