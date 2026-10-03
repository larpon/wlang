struct Wrap {
	n    int
	tags []string
}

fn test_comptime_if_typeof_cond() {
	$if $typeof(int).kind == TypeInfoKind.primitive {
		println('prim')
	} $else {
		println('other')
	}
	$if $typeof(Wrap).kind == TypeInfoKind.struct {
		println('struct')
	}
	$if $sizeof(int) == 4 {
		println('int4')
	}

	$if Wrap{n: 2, tags: []string{}}.n == 2 {
		println('vm')
	}
}
