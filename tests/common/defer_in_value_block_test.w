fn maybe_int(ok bool) !int {
	if ok {
		return 1
	}
	return error('no')
}

fn pick_if_value(ok bool, log &[]string) int {
	x :: if ok {
		defer {
			log << 'defer if'
		}
		log << 'body if'
		10
	} else {
		20
	}
	return x
}

fn pick_or_value(ok bool, log &[]string) int {
	y :: maybe_int(ok) or {
		defer {
			log << 'defer or'
		}
		log << 'body or'
		7
	}
	return y
}

fn assign_or_value(ok bool, log &[]string) int {
	z := 0
	z = maybe_int(ok) or {
		defer {
			log << 'defer assign'
		}
		8
	}
	return z
}

fn test_defer_in_if_expr_block() {
	log := []string{}
	assert pick_if_value(true, &log) == 10
	assert log == ['body if', 'defer if']
	assert pick_if_value(false, &log) == 20
	assert log.len == 2
}

fn test_defer_in_or_block() {
	log := []string{}
	assert pick_or_value(false, &log) == 7
	assert log == ['body or', 'defer or']
	assert pick_or_value(true, &log) == 1
	assert log.len == 2
	assert assign_or_value(false, &log) == 8
	assert log.len == 3
	assert log[2] == 'defer assign'
}
