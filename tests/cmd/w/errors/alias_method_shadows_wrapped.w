struct Inner {
  v int
}

fn (i Inner) tag() int {
  return 1
}

alias MyAlias = Inner

fn (a MyAlias) tag() int {
  return 2
}

fn main() {
  a := MyAlias{v: 0}
  println(a.tag())
}
