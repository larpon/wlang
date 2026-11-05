fn parse(ok bool) !int {
	if ok {
		return 5
	}
	return error('boom', code: 7)
}

fn main() {
	good :: parse(true) or {
		assert false
		0
	}
	assert good == 5

	bad :: parse(false) or {
		assert err.code == 7
		assert err.msg() == 'boom'
		err.code + 1
	}
	assert bad == 8
}
