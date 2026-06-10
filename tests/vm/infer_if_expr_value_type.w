struct Box {
  v int
}

fn (b Box) get() int {
  return b.v
}

cond := true
picked :: if cond { Box{v: 10} } else { Box{v: 20} }
assert picked.get() == 10
assert picked.v == 10

n := 2
chosen :: if n == 1 { Box{v: 1} } else if n == 2 { Box{v: 2} } else { Box{v: 3} }
assert chosen.get() == 2

s :: 'heyo'.substr(1, 3)
assert s == 'ey'
