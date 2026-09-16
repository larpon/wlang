struct Box.<$T> {
	v $T
}

struct Pair.<$K, $V> {
	k $K
	v $V
}

struct Holder {
	b Box.<int>
	p Pair.<u8, f64>
}

fn main() {
	assert $sizeof(Holder) == 24
	assert $offsetof(Holder.p) == 8
	assert $typeof(Holder).size == 24

	assert $sizeof(Box.<int>) == 4
	assert $sizeof(Box.<f64>) == 8
	assert $sizeof(Pair.<u8, f64>) == 16
	assert $typeof(Box.<int>).size == 4
	assert $typeof(Box.<f64>).size == 8

	assert $sizeof(Box.<Box.<int>>) == 4
	assert $typeof(Box.<Box.<f64>>).size == 8

	assert $typeof(Box.<int>).name == 'Box_int'
	assert $typeof(Box.<int>).kind == .struct

	fields := 0
	$for f in $typeof(Pair.<u8, f64>).fields {
		fields = fields + 1
	}
	assert fields == 2
}
