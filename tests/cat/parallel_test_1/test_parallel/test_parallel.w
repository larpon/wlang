$import math
$import './helper' as helper
$load './values.w'

enum Color {
  red
  green
  blue
}

struct Point {
  x int
  y int
}

fn answer() int {
  return c_answer
}

fn greeting() string {
  return c_greeting
}

fn doubled(n int) int {
  return helper.double(n)
}

fn abs_val(x f64) f64 {
  return math.abs(x)
}

fn is_green() bool {
  c := Color.green
  return c == Color.green
}

fn point_sum(x int, y int) int {
  p := Point{x: x, y: y}
  return p.x + p.y
}

// TODO: these do not work:
// fn is_loaded_green() bool {
//   c := LoadedColor.green
//   return c == LoadedColor.green
// }
//
// fn loaded_point_sum(x int, y int) int {
//   p := LoadedPoint{x: x, y: y}
//   return p.x + p.y
// }
