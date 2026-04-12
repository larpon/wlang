import w.asserts

fn test_comptime_if_os_linux_is_true() {
	value := asserts.interpret_code('
		result := "unknown"
		\$if @os.linux {
			result = "linux"
		}
		result
	') or {
		panic(err)
	}
	assert value is string
	assert (value as string) == 'linux', 'expected "linux", got "${value}"'
}

fn test_comptime_if_os_linux_else_not_taken() {
	value := asserts.interpret_code('
		result := "unknown"
		\$if @os.linux {
			result = "linux"
		} \$else {
			result = "not linux"
		}
		result
	') or {
		panic(err)
	}
	assert value is string
	assert (value as string) == 'linux', 'expected "linux", got "${value}"'
}

fn test_comptime_if_os_windows_is_false_on_linux() {
	value := asserts.interpret_code('
		result := "unknown"
		\$if @os.windows {
			result = "windows"
		} \$else {
			result = "not windows"
		}
		result
	') or {
		panic(err)
	}
	assert value is string
	assert (value as string) == 'not windows', 'expected "not windows", got "${value}"'
}
