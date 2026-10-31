fn main() {
	is_big := true
	small := (if is_big { 300 } else { 2 }) + u8(1)
	println(small)
}
