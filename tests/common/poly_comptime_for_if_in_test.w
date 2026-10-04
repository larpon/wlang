struct Row {
	a int @[hidden]
	b int
	c int
}

fn names_in(v $T) string {
	s := ''
	$for f in $typeof(T).fields {
		$if f.name in ['a', 'c'] {
			s = '${s}${f.name}'@temp
		}
	}
	return s
}

fn names_not_in(v $T) string {
	s := ''
	$for f in $typeof(T).fields {
		$if f.name !in ['a'] {
			s = '${s}${f.name}'@temp
		}
	}
	return s
}

fn count_lit_in(v $T) int {
	n := 0
	$for f in $typeof(T).fields {
		$if 'x' in ['x'] {
			n++
		}
	}
	return n
}

fn visible(v $T) string {
	s := ''
	$for f in $typeof(T).fields {
		$if !('hidden' in f.attributes) {
			s = '${s}${f.name}'@temp
		}
	}
	return s
}

fn hidden(v $T) string {
	s := ''
	$for f in $typeof(T).fields {
		$if 'hidden' in f.attributes {
			s = '${s}${f.name}'@temp
		}
	}
	return s
}

fn test_poly_comptime_for_if_in() {
	r := Row{}
	assert names_in(r) == 'ac'
	assert names_not_in(r) == 'bc'
	assert count_lit_in(r) == 3
	assert visible(r) == 'bc'
	assert hidden(r) == 'a'
}
