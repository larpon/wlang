$test {
	os: linux
}

fn test_comptime_if_os_linux_is_true() {
	result := 'unknown'
	$if @os.linux {
		result = 'linux'
	}
	assert result == 'linux'
}

fn test_comptime_if_os_linux_else_not_taken() {
	result := 'unknown'
	$if @os.linux {
		result = 'linux'
	} $else {
		result = 'not linux'
	}
	assert result == 'linux'
}

fn test_comptime_if_os_windows_is_false_on_linux() {
	result := 'unknown'
	$if @os.windows {
		result = 'windows'
	} $else {
		result = 'not windows'
	}
	assert result == 'not windows'
}

fn test_comptime_if_os_linux_is_true_expr() {
	result :: $if @os.linux { 'linux' } $else { 'unknown' }
	assert result == 'linux'
}

fn test_comptime_if_os_linux_else_not_taken_expr() {
	result :: $if @os.linux { 'linux' } $else { 'not linux' }
	assert result == 'linux'
}

fn test_comptime_if_os_windows_is_false_on_linux_expr() {
	result :: $if @os.windows { 'windows' } $else { 'not windows' }
	assert result == 'not windows'
}
