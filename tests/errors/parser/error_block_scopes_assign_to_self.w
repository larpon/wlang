// w:fmt off
a := 1
{
  b := 2
  {
    c := c + 3 // error
    println(a + b + c)
    assert a + b + c == 7
  }
}
