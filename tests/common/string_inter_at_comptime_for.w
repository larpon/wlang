struct Tune {
	speed f32
	turn  f32
}

fn main() {
	$for f in $typeof(Tune).fields {
		println('${f.name} sized ${f.type.size}'@comptime)
	}
}
