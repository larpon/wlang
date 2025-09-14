a := 1
{
  b := 2
  {
    c := 3
    a = a + 1 // (assignment should be allowed)
    println(a + b + c)
    assert a + b + c == 7
  }
}
