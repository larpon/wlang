// w:fmt off
struct Struct {
  f1 int
  f2 string
  f3 f64
}

s := Struct{
  f1: 2
  gg: 'hoho' // <- this should error
}
println(s)
