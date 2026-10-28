// w:fmt off
fn f() int { return error('boom', code: 1) }
fn main() { x := f() }
