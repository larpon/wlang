// w:fmt off
struct St { v int }
struct Other { z int }
fn f() !St { return St{v: 1} }
fn main() { s := f() or { println(0) Other{z: 9} } assert s.v == 1 }
