w := 4
w = 2
{
  w = 6
  ww := 3
  {
    ww = 6
    w = 42
  }
  assert ww == 6
}
assert w == 42
