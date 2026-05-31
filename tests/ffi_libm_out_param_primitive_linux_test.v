import w.asserts

fn test_ffi_libm_out_param_int_via_frexp() {
	$if linux {
		// frexp(8.0, &e): e = 4
		v := asserts.interpret_code("
			libm :: \$system_library 'libm'
			fn frexp(value f64, exp &int) f64 \$foreign libm
			fn run() int {
				e := 0
				frexp(8.0, &e)
				return e
			}
			run()
		")!
		assert v.as_int() == 4, 'expected e=4 after frexp(8.0, &e), but got ${v}'
	}
}

fn test_ffi_libm_out_param_f32_via_modff() {
	$if linux {
		v := asserts.interpret_code("
			libm :: \$system_library 'libm'
			fn modff(value f32, iptr &f32) f32 \$foreign libm
			fn run() f32 {
				ip :f32: 0.0
				modff(3.75, &ip)
				return ip
			}
			run()
		")!
		got := v.as_f32()
		assert got > 2.99 && got < 3.01, 'expected iptr ~3.0 after modff(3.75, &ip), but got ${got}'
	}
}
