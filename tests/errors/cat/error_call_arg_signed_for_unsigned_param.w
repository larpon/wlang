fn flags(mask u32) u32 {
	return mask
}

fn main() {
	n := int(32)
	println(flags(n).str())
}
