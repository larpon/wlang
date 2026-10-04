struct Row {
	a int @[cmd]
	b int
}

fn test_if_eval_with_sibling_for() {
	r := Row{a: 1, b: 2}
	sum := 0
	$for f in $typeof(Row).fields {
		$if f.attributes.len > 0 && f.name.len == 1 {
			sum += r.$(f.name)
		}
	}
	s := ''
	$for f in $typeof(Row).fields {
		s = '${s}${f.name}=${r.$(f.name)}'@temp
	}
	assert sum == 1
	assert s == 'a=1b=2'
}
