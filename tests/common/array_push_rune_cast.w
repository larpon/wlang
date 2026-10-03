fn main() {
	out := []rune{}
	cp := u32(104)
	out << rune(cp)
	out << `i`
	r := rune(33)
	out << r
	assert out.len == 3
	println('${out[0]}${out[1]}${out[2]}')
}
