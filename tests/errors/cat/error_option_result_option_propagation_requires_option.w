// w:fmt off
fn maybe() ?int { return 5 }
fn f() int { x := maybe()! }
fn main() { y := f() }
