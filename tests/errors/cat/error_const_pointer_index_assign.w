fn main() {
	buf := [4]u8{}
	p :: &u8(&buf[0])
	p[1] = 7
	println(buf[1])
}
