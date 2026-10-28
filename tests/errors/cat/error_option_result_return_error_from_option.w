// w:fmt off
fn y() ?u8 { return error('oops', code: 1) }
fn main() { z := y() or { u8(0) } }
