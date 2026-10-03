$import '../ctpolyval' as ctpolyval

pub struct Box {
	n int
}

pub fn (b &Box) make_value(x $T) ctpolyval.Val {
	$if $typeof(T).name == 'Box' {
		return ctpolyval.Val{n: 99}
	} $else {
		return ctpolyval.value_of(x)
	}
}

pub fn (b &Box) push_val(v ctpolyval.Val) int {
	return b.make_value(v).n
}
