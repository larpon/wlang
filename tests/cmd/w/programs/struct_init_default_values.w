c_val :: 999

fn default_val() int {
  return 256
}

struct St1 {
  f1 int = $run default_val()
}

struct St2 {
  f1 int = c_val
}

fn main() {
  st1 :: St1{}
  println(st1.f1)
  st2 :: St2{}
  println(st2.f1)
  assert st1.f1 == 256
  assert st2.f1 == 999
}
