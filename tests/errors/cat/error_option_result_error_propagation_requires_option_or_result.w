// w:fmt off
 // TODO: nice to have - add name of enclosing function in error message
fn can_error() !int { return 5 }
fn f() int { x := can_error()! }
fn main() { y := f() }
