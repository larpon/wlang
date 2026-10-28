// w:fmt off
fn f() !int { return 1 }
fn main() { n := f() or { error('boom', code: 1) } assert n == 1 }
