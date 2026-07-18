// w:fmt off
struct St {
  f1 int
  f2 f32
  f3 string
}

fn main() {
  st1 := St{f1: 3, f2: 2.0, f3: 'f3'}
  st2 := St{ ...st1,f3: 'f3-spread' }
  st3 := St{
    ...st2,
    f1: 1000000,
    f3: 'a longer string value so the init will not fit on a single line when formatted here'
  }
  println(st3.f1)
}
