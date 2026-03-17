struct Color {
  r int = 255
  g int = 128
  b int = 0
}
struct Person {
  age int = 25
  score int = 100
  level int = 1
}
struct Config {
  width int = 800
  height int = 600
  depth int = 32
}
struct Rect {
  x1 int = 0
  y1 int = 0
  x2 int = 100
  y2 int = 100
}
struct Task {
  priority int = 5
  status int = 0
  retries int = 3
}
struct Account {
  balance int = 0
  limit int = 1000
}
struct Sensor {
  rate int = 60
  threshold int = 50
  gain int = 1
}
struct Vehicle {
  speed int = 0
  fuel int = 100
  gear int = 1
}
struct Message {
  code int = 200
  size int = 0
}
struct Metric {
  count int = 0
  total int = 0
  peak int = 0
}

fn main() {
  c :: Color{}
  p :: Person{}
  cfg :: Config{}
  r :: Rect{}
  t :: Task{}
  a :: Account{}
  s :: Sensor{}
  v :: Vehicle{}
  m :: Message{}
  mt :: Metric{}
  println(c.r)
  println(p.age)
  println(cfg.width)
  println(r.x2)
  println(t.priority)
  println(a.limit)
  println(s.rate)
  assert c.r == 255
  assert c.g == 128
  assert c.b == 0
  assert p.age == 25
  assert p.score == 100
  assert p.level == 1
  assert cfg.width == 800
  assert cfg.height == 600
  assert cfg.depth == 32
  assert r.x1 == 0
  assert r.x2 == 100
  assert t.priority == 5
  assert t.retries == 3
  assert a.balance == 0
  assert a.limit == 1000
  assert s.rate == 60
  assert s.threshold == 50
  assert v.speed == 0
  assert v.fuel == 100
  assert v.gear == 1
  assert m.code == 200
  assert mt.count == 0
  assert mt.peak == 0
}
