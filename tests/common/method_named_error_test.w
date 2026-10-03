$import './test_modules/testerrmod' as errmod

@[params]
struct Cfg {
	num int
}

struct Rec {
	total int
}

fn (r &Rec) error(msg string, cfg Cfg) {
	r.total = r.total + cfg.num
}

fn (r &Rec) check(n int) !int {
	if n < 0 {
		return error('negative')
	}
	return n
}

fn test_method_named_error() {
	r := Rec{}
	r.error('boom', num: 2)
	assert r.total == 2
	v := r.check(-1) or {
		assert err.msg() == 'negative'
		0
	}
	assert v == 0
	assert r.check(7) or { -1 } == 7

	m := errmod.Rec{}
	m.error('boom', num: 3)
	assert m.total == 3
	mv := m.check(-1) or {
		assert err.msg() == 'negative in module'
		0
	}
	assert mv == 0
}
