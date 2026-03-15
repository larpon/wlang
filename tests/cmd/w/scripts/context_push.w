fn read_ctx() {
  println(context.user_index)
}

context.user_index = 1
println(context.user_index)
push_context {
  context.user_index = 2
  println(context.user_index)
  push_context {
    context.user_index = 3
    println(context.user_index)
    read_ctx()
  }
  println(context.user_index)
}
println(context.user_index)
