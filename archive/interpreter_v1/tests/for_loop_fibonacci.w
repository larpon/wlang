// Ported from the Lox version:
// https://craftinginterpreters.com/control-flow.html#desugaring
a := 0
temp := 0
for b := 1; a < 10000; b = temp + b {
  println(a)
  temp = a
  a = b
}
assert a == 10946 // due to the last a = b in iteration
// 0
// 1
// 1
// 2
// 3
// 5
// 8
// 13
// 21
// 34
// 55
// 89
// 144
// 233
// 377
// 610
// 987
// 1597
// 2584
// 4181
// 6765
