libtag :: $system_library 'libc'

$c libtag {
	#include "@code.root/foreign_struct_tag_name.h"
}

@[foreign: libtag]
struct W_TagOnly {
	a int
	b int
}

@[foreign: libtag]
union W_TagUnion {
	i int
}

@[foreign: libtag; typedef]
struct W_TypedefOnly {
	x int
}

fn main() {
	t :: W_TagOnly{
		a: 1
		b: 2
	}
	assert t.a == 1
	assert t.b == 2

	u :: W_TagUnion{
		i: 7
	}
	assert u.i == 7

	d :: W_TypedefOnly{
		x: 9
	}
	assert d.x == 9
}
