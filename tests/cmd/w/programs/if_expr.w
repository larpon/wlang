fn main() {
  x :: if true { 1 } else { 2 }
  println(x)

  y :: if false { 'no' } else { 'yes' }
  println(y)

  z :: if false { 1 } else if true { 2 } else { 3 }
  println(z)

  a :: if true { w := 10; w + 5 } else { 0 }
  println(a)
}
