struct Gadget {
	n int
}

fn main() {
	$for f in $typeof(Gadget).fields {
		println(f.is_option)
	}
}
