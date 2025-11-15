struct Struct {
  f1 int
  f2 string
  f3 f64
}

s := Struct{
  f1: 2
  f2: 'two'
}

f1 := 1
f1 = 3

println(f1)
println(s)
assert f1 == 3
assert s.f1 == 2
