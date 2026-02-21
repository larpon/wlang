fn add(a int, b int) int {
  return a + b
}

constant :: 40 // "::" assign at *compile time*
constant_value :: $run add(2, constant / 2) // == 22, call "add" function at *compile time* and assign value

fn main() {
  println($run add(constant_value, 2))
  assert $run add(constant_value, 2) == 24
}
