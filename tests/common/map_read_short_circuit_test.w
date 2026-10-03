union Val {
	nums [2]i64
	name string
}

struct Item {
	is_name bool
	v       Val
}

fn is_known(it Item, names #[string]bool) bool {
	return it.is_name && names[it.v.name]
}

fn is_unknown(it Item, names #[string]bool) bool {
	return !it.is_name || !names[it.v.name]
}

fn test_map_read_short_circuit() {
	names := #{'x': true}
	a := Item{
		is_name: true
		v:       Val{
			name: 'x'
		}
	}
	b := Item{
		is_name: false
		v:       Val{
			nums: [2]i64{0x7fff0000dead, 0x7fffffff}
		}
	}
	assert is_known(a, names)
	assert !is_known(b, names)
	assert !is_unknown(a, names)
	assert is_unknown(b, names)
	counts := #[string]int{}
	counts['x'] = 3
	for k in ['x', 'y'] {
		if k in counts && counts[k] > 2 {
			println('${k} has ${counts[k]}')
		}
	}
}
