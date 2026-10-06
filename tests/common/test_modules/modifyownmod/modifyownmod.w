struct Opt {
	x int = 3
}

fn make() $T
$modify {
	ti := $typeof(T)
	return ti.kind == TypeInfoKind.struct
} {
	return T{}
}

fn four() int {
	o := Opt{}
	return o.x + 1
}

run_four :: $run four()

pub fn made_x() int {
	o := make.<Opt>()
	return o.x
}

pub fn ran() int {
	return run_four
}
