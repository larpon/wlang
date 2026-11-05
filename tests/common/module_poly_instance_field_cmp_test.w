$import './test_modules/polymapped' as polymapped

struct Cfg {
	name string = 'def'
}

fn test_module_poly_instance_field_cmp() {
	m :: polymapped.make_mapped.<Cfg>('unmatched')
	assert m.no_matches == ['unmatched']
	assert m.res.name == 'def'
}
