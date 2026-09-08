$import './test_modules/polymapped' as polymapped
$import './test_modules/samenamecfg' as samenamecfg

struct Cfg {
	name string = 'def'
}

fn main() {
	m := polymapped.make_mapped.<Cfg>('unmatched')
	other := samenamecfg.Cfg{n: 42}
	assert m.res.name == 'def'
	assert m.no_matches == ['unmatched']
	assert other.n == 42
}
