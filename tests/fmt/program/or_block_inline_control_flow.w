// w:fmt off
fn fail(ok bool) !int {
if ok {
return 10
}
return error('nope')
}
fn early(ok bool) int {
x := fail(ok) or { return -1 }
return x
}
fn bare(ok bool) {
fail(ok) or { return }
}
fn kept_expanded(ok bool) int {
x := fail(ok) or {
return -1
}
return x
}
fn loops() {
for i in 0..10 {
fail(i > 5) or { continue }
fail(i > 8) or { break }
}
}
fn main() {
println(early(true))
}
