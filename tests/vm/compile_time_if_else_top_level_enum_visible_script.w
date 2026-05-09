// Script-mode form of `compile_time_if_else_top_level_enum_visible.w`.
$if @os.linux {
  enum Color {
    red
    green
    blue
  }
} $else {
  enum Color {
    red
    green
  }
}

c := Color.green
println(c)
