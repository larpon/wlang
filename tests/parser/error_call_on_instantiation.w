struct Struct {
  f1 int
  f2 string
  f3 f64
}

fn (s Struct) add(i int) Struct {
  s.f1 += i
  return s
}

ins := Struct{}.add(1).add(41) // error: TODO: needs work for better error/handling message
println(ins)
