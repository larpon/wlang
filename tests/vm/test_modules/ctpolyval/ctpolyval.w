pub struct Val {
	n int
}

pub fn value_of(x $T) Val {
	$if $typeof(T).name == 'Val' {
		return x
	} $else {
		return Val{n: int(x)}
	}
}
