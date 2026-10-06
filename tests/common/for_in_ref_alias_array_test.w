alias Bb = []u8

fn (b &Bb) sum() int {
	s := 0
	for _, v in b {
		s += int(v)
	}
	return s
}

fn test_for_in_ref_alias_array() {
	x :Bb= []u8{}
	x << u8(4)
	x << u8(5)
	println(x.sum())
}
