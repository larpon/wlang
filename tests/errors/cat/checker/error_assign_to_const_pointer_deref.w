struct Cell {
  v int
}

fn main() {
  c :: &Cell{v: 1}
  *c = Cell{v: 42}
}
