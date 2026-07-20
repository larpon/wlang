pub fn cleanup_ok(b bool) !int {
	defer {
		_ := b
	}
	if !b {
		return error('boom')
	}
	return 7
}

pub fn describe(b bool) !string {
	if !b {
		return error('code path', code: 3)
	}
	return 'ok'
}

pub fn message(b bool) string {
	return describe(b) or { err.msg() }
}

pub fn platform() string {
	$if @os.linux {
		x := 'linux'
		$if @os.windows {
			x = 'windows-sub'
		} $else {
			x = 'linux-sub'
		}
		return x
	} $else $if @os.macos {
		return 'macos'
	} $else {
		return 'other'
	}
}
