struct Pair {
	x int
}

fn main() {
	$for f in $typeof(Pair).fields {
		f.attributes << 'z'
	}
}
