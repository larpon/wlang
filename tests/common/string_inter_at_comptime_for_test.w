struct Tune {
	speed f32
	turn  f32
}

fn test_string_inter_at_comptime_for() {
	$for f in $typeof(Tune).fields {
		println('${f.name} sized ${f.type.size}'@comptime)
	}
}
