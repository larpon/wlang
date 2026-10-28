// w:fmt off
union Union {
  f1 int
  f2 string
  f3 f64
}

u := Union{
  gg: 'hoho' // <- this should error
}
println(u)
