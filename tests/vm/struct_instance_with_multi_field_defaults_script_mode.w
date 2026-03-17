struct Vec {
  f1 int = 1
  f2 int = 2
  f3 int = 3
}

v := Vec{}
println(v.f1)
println(v.f2)
println(v.f3)
assert v.f1 == 1
assert v.f2 == 2
assert v.f3 == 3
