fn main() {
  // Arithmetic
  x := 10
  x += 5
  println(x) // 15

  x -= 3
  println(x) // 12

  x *= 2
  println(x) // 24

  x /= 6
  println(x) // 4

  x = 10
  x %= 3
  println(x) // 1

  // Bitwise
  b := 255
  b &= 15
  println(b) // 15

  b |= 240
  println(b) // 255

  b ^= 15
  println(b) // 240

  s := 1
  s <<= 4
  println(s) // 16

  s >>= 2
  println(s) // 4

  // Logical
  t := true
  t &&= false
  println(t) // false

  f := false
  f ||= true
  println(f) // true
}
