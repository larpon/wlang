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
