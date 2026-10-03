struct Mixed {
	a int
	b string
}

fn kindnum(v $T) int {
	$if $typeof(T).kind == TypeInfoKind.string {
		return 10
	} $else {
		return 1
	}
}

fn show(x $T) int {
	$if $typeof(T).kind == TypeInfoKind.struct {
		n := 0
		$for f in $typeof(T).fields {
			fv := x.$(f.name)
			n = n + kindnum(fv)
		}
		return n
	} $else {
		return 0
	}
}

fn test_comptime_for_local_types() {
	m := Mixed{a: 1, b: 'x'}
	assert show(m) == 11
	println('${show(m)}')
}
