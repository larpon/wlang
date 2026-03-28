fn main() {
  s :: 'abc'
  x :: match s {
    'aaa' { 1 }
    'abc' { 2 }
    else { 3 }
  }
  println(x)

  y :: match 42 {
    0 { 'zero' }
    42 { 'forty-two' }
    else { 'other' }
  }
  println(y)
}
