a := 1
{
  b := 2
  {
    c := 3
    // shadowing is disallowed (re-declare of parent local):
    b := 0 // Should error
    println(a + b + c)
  }
}
