// Number formatting shared by the dump tools.
$import strings

// numn returns `n` as `digits` decimal digits, zero padded.
fn numn(n int, digits int) string {
	sb := strings.new_builder(digits + 1)
	p := 1
	for i := 1; i < digits; i++ {
		p = p * 10
	}
	for p > 0 {
		sb.write_byte(u8(48 + (n / p) % 10))
		p = p / 10
	}
	return sb.clone()
}
