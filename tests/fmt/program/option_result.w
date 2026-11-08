// w:fmt off
struct Box{
v int
}
alias Boxed = Box
enum Color{
red
green
blue
}
fn (b Box) doubled() int {
return b.v * 2
}
fn option(x int) ?int {
if x < 0 {
return none
}
return x
}
fn result(x int) !Box {
if x < 0 {
return error('negative')
}
return Box{v: x}
}
fn propagated_option() ?int {
v := option(1)?
return v
}
fn propagated_result() !int {
r := result(1)!
return r.v
}
fn main() {
b := Box{v: 21}
println(b.doubled())
c := Color.green
println(c)
n := option(5) or { 0 }
println(n)
r := result(3) or { Box{v: 0} }
println(r.v)
}
