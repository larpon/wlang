const a := "global"
{
  fn show_a() string {
    return a
  }

  assert show_a() == 'global'
  a = "block" // this should error
}
