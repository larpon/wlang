pub fn fail_int(ok bool) !int {
	if ok {
		return 42
	}
	return error('boom from module')
}

pub fn fail_string(ok bool) !string {
	if ok {
		return 'fine'
	}
	return error('bad ${40 + 2}', code: 7)
}

@[params]
pub struct Cfg {
	num int
}

pub struct Rec {
	total int
}

pub fn (r &Rec) error(msg string, cfg Cfg) {
	r.total = r.total + cfg.num
}

pub fn (r &Rec) check(n int) !int {
	if n < 0 {
		return error('negative in module')
	}
	return n
}
