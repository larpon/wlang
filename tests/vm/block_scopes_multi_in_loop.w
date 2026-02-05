for i := 2; i > 0; i-- {
  a := 1
  {
    b := 2
    {
      c := 3
      println(a + b + c)
      assert a + b + c == 6
    }
  }
  {
    b := 2
    {
      c := 3
      println(a + b + c)
      assert a + b + c == 6
    }
  }
  {
    b := 2
    {
      c := 3
      println(a + b + c)
      assert a + b + c == 6
    }
  }
}
