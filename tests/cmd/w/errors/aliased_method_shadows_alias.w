struct Inner {
  v int
}

alias MyAlias = Inner

fn (a MyAlias) tag() int {
  return 2
}

fn (i Inner) tag() int {
  return 1
}

fn main() {
  i := Inner{v: 0}
  println(i.tag())
}
