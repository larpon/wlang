s :: 'abc'
match s {
  'aaa' {
    println(s)
  }
  'bbb' {
    println(s)
  }
  'abc' {
    println(s)
  }
  else {
    println('no match')
  }
}
