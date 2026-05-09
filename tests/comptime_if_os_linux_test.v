import w.asserts
import w.bytecode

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
	assert value is bytecode.Struct
	assert value.wstring_to_vstring() == 'linux', 'expected "linux", got "${value}"'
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
	assert value is bytecode.Struct
	assert value.wstring_to_vstring() == 'linux', 'expected "linux", got "${value}"'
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
	assert value is bytecode.Struct
	assert value.wstring_to_vstring() == 'not windows', 'expected "not windows", got "${value}"'
}

fn test_comptime_if_os_linux_is_true_expr() {
	value := asserts.interpret_code('
		result :: \$if @os.linux { "linux" } \$else { "unknown" }
		result
	') or {
		panic(err)
	}
	assert value is bytecode.Struct
	assert value.wstring_to_vstring() == 'linux', 'expected "linux", got "${value}"'
}

fn test_comptime_if_os_linux_else_not_taken_expr() {
	value := asserts.interpret_code('
		result :: \$if @os.linux { "linux" } \$else { "not linux" }
		result
	') or {
		panic(err)
	}
	assert value is bytecode.Struct
	assert value.wstring_to_vstring() == 'linux', 'expected "linux", got "${value}"'
}

fn test_comptime_if_os_windows_is_false_on_linux_expr() {
	value := asserts.interpret_code('
		result :: \$if @os.windows { "windows" } \$else { "not windows" }
		result
	') or {
		panic(err)
	}
	assert value is bytecode.Struct
	assert value.wstring_to_vstring() == 'not windows', 'expected "not windows", got "${value}"'
}
