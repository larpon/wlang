struct Pair {
	x int @[short: x]
}

fn main() {
	$for f in $typeof(Pair).fields {
		f.attributes.free()
	}
}
