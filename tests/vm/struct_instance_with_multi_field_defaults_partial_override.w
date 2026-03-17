struct Config {
  f1 int = 100
  f2 int = 200
}

fn main() {
  c :: Config{f2: 999}
  println(c.f1)
  println(c.f2)
  assert c.f1 == 100
  assert c.f2 == 999
}
