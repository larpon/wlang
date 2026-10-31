enum Color {
	red
}

fn main() {
	$for f in $typeof(Color).fields {
		println(f.name)
	}
}
