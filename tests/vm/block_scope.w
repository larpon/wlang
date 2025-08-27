a := 1
{
  b := 2
  {
    c := 3
    // TODO: allow: a = a + 1 (assignment)
    // TODO: disallow: a := 0 (re-declare)
    println(a + b + c)
    assert a + b + c == 6
  }
}
