struct Leaf {
  v int
}

fn (l Leaf) bump(by int) int {
  return l.v + by
}

struct Holder {
  leaf Leaf
}

struct Outer {
  h Holder
}

fn main() {
  o := Outer{h: Holder{leaf: Leaf{v: 5}}}
  assert o.h.leaf.bump(7) == 12
  assert o.h.leaf.bump(0) == 5
}
