// w:fmt off
fn freq(id int) f32 {
return match id {
0 { 130.81 }
1 { 164.81 }
2 { 174.61 }
else { 0.0 }
}
}
fn classify(n int) int {
r := 0
match n {
0 { r = 1 }
1 {
tmp := n + 5
r = tmp
}
else { r = -1 }
}
return r
}
fn group(ch rune) string {
return match ch {
` `,`\t`,  `\r` { 'ws' }
`a`, `b` { 'ab' }
else { 'other' }
}
}
fn main() {
println(freq(1))
println(classify(1))
println(group(`a`))
}
