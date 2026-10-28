// w:fmt off
fn f() !int { return 1 }
fn main() { n := f() or { 'nope' } assert n == 1 }
