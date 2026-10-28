// w:fmt off
fn f() !int { return none }
fn main() { x := f() or { 0 } }
