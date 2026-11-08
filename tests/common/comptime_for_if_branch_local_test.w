struct Point {
	xs []int
}

fn fill(p &$T) {
	$for field in $typeof(T).fields {
		$if field.type.name == '[]int' {
			values := [1, 2]
			for v in values {
				p.$(field.name) << v
			}
		}
	}
}

fn test_for_in_over_local_of_comptime_if_branch() {
	p := Point{}
	fill(&p)
	assert p.xs == [1, 2]
}
