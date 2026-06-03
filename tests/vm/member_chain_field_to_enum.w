enum Color {
  red
  green
  blue
}

struct Inner {
  c Color
}

struct Mid {
  inner Inner
}

struct Outer {
  mid Mid
}

fn main() {
  o := Outer{mid: Mid{inner: Inner{c: Color.green}}}
  assert o.mid.inner.c == Color.green
}
