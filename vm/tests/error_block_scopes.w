a := 1
{
  b := 2
  {
    c := 3
    // disallowed (re-declare of outer local):
    b := 0 // Should error
    println(a + b + c)
  }
}
