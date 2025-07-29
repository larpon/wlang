a := "global"
{
  fn show_a() {
    println(a)
  }

  show_a()
  a := "block" // ... can not redeclare variable "a"
  show_a()
}
