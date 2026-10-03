fn loaded_fail(ok bool) !int {
	if ok {
		return 7
	}
	return error('loaded boom', code: 3)
}
