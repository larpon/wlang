struct Gadget {
	n int
}

fn main() {
	$for f in $typeof(Gadget).fields {
		println(f.return_type.name)
	}
}
