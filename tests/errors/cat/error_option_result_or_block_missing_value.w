// w:fmt off
fn f() !int { return 1 }
fn main() { n := f() or { assert false, 'no int' } assert n == 1 }
