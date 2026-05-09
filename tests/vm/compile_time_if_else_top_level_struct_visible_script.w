// Script-mode form of `compile_time_if_else_top_level_struct_visible.w`.
$if @os.linux {
  struct Point {
    x int = 1
    y int = 2
  }
} $else {
  struct Point {
    x int = 10
    y int = 20
  }
}

p := Point{}
println(p.x)
assert p.x == 1
assert p.y == 2
