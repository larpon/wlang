fn foo() {
  println(context.user_index)
}

fn bar() {
  context.user_index = 999
  println(context.user_index)
}

fn main() {
  context.user_index = 42
  foo()
  bar()
  println(context.user_index)
}
