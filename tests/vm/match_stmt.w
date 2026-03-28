s :: 'abc'
match s {
  'aaa' {
    println(s)
    assert false
  }
  'bbb' {
    println(s)
    assert false
  }
  'abc' {
    println(s)
    assert s == 'abc'
  }
  else {
    println('no match for "abc"')
    assert false
  }
}
