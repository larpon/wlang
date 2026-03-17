struct Alpha {
  f1 int = 1
  f2 int = 2
  f3 int = 3
}
struct Bravo {
  f1 int = 10
  f2 int = 20
  f3 int = 30
}
struct Charlie {
  f1 int = 100
  f2 int = 200
}
struct Delta {
  f1 int = 4
  f2 int = 5
  f3 int = 6
  f4 int = 7
}
struct Echo {
  f1 int = 11
  f2 int = 22
  f3 int = 33
}
struct Foxtrot {
  f1 int = 50
  f2 int = 60
}
struct Golf {
  f1 int = 70
  f2 int = 80
  f3 int = 90
}
struct Hotel {
  f1 int = 111
  f2 int = 222
  f3 int = 333
}
struct India {
  f1 int = 8
  f2 int = 9
}
struct Juliet {
  f1 int = 41
  f2 int = 42
  f3 int = 43
}
struct Kilo {
  f1 int = 500
  f2 int = 600
  f3 int = 700
}
struct Lima {
  f1 int = 13
  f2 int = 14
}
struct Mike {
  f1 int = 15
  f2 int = 16
  f3 int = 17
}
struct November {
  f1 int = 18
  f2 int = 19
  f3 int = 20
}
struct Oscar {
  f1 int = 21
  f2 int = 23
}

fn main() {
  a :: Alpha{}
  b :: Bravo{}
  c :: Charlie{}
  d :: Delta{}
  e :: Echo{}
  f :: Foxtrot{}
  g :: Golf{}
  h :: Hotel{}
  i :: India{}
  j :: Juliet{}
  k :: Kilo{}
  l :: Lima{}
  m :: Mike{}
  n :: November{}
  o :: Oscar{}
  println(a.f1)
  println(b.f2)
  println(d.f4)
  println(h.f3)
  assert a.f1 == 1
  assert a.f2 == 2
  assert a.f3 == 3
  assert b.f1 == 10
  assert b.f2 == 20
  assert b.f3 == 30
  assert c.f1 == 100
  assert c.f2 == 200
  assert d.f1 == 4
  assert d.f4 == 7
  assert e.f1 == 11
  assert e.f3 == 33
  assert f.f1 == 50
  assert f.f2 == 60
  assert g.f1 == 70
  assert g.f3 == 90
  assert h.f1 == 111
  assert h.f3 == 333
  assert i.f1 == 8
  assert i.f2 == 9
  assert j.f1 == 41
  assert j.f3 == 43
  assert k.f1 == 500
  assert k.f3 == 700
  assert l.f1 == 13
  assert l.f2 == 14
  assert m.f1 == 15
  assert m.f3 == 17
  assert n.f1 == 18
  assert n.f3 == 20
  assert o.f1 == 21
  assert o.f2 == 23
}
