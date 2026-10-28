// w:fmt off
fn can_error() !int { return 5 }
fn wrap() ?int { return can_error() }
fn main() { y := wrap() or { 0 } }
