// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings

c_native_params_max :: 6 // max parameter count of native method

// Native can be used by W code to implement a Java `native` method, made by `native0` ... `native6` and `native_void0` ... `native_void6`.
pub struct Native {
	name        string
	c_fn        &void
	param_codes [6]string
	param_count int
	ret_code    string
}

// register registers `natives` as `native` methods of class `c` with `RegisterNatives`.
pub fn register(env &Env, c &ClassBinding, natives []Native) ! {
	cls := c.resolve(env)!
	// `JNINativeMethod` is `{char* name; char* signature; void* fnPtr}`
	methods := []u64{len: natives.len * 3, init: 0, @allocator: context.temp_allocator}
	for i, n in natives {
		sb := strings.new_builder(64, context.temp_allocator)
		sb.write_byte(`(`)
		for k in 0..n.param_count {
			write_type_code(sb, n.param_codes[k])
		}
		sb.write_byte(`)`)
		write_type_code(sb, n.ret_code)
		sb.write_byte(0)
		name_slot := &&void(&methods[i * 3])
		*name_slot = &void(c_string(n.name, context.temp_allocator))
		sig_slot := &&void(&methods[i * 3 + 1])
		*sig_slot = &void(sb.data)
		fn_slot := &&void(&methods[i * 3 + 2])
		*fn_slot = n.c_fn
	}
	if FnI_ppi(fn_at(env, 215))(env, cls, &void(&methods[0]), i32(natives.len)) != c_ok {
		env.check() or { return error('jni: RegisterNatives of `${c.name}` failed: ${err.msg()}'@error, code: c_error_jni) }
		return error('jni: RegisterNatives of `${c.name}` failed'@error, code: c_error_jni)
	}
}

// native0 returns native method `name`, with signature `f`, with 0 parameters returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native0(name string, f fn (&Env, $O) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_count: 0
		ret_code:    type_code.<R>()
	}
}

// native_void0 returns native method `name`, with signature `f`, with 0 parameters returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void0(name string, f fn (&Env, $O), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_count: 0
		ret_code:    'V'
	}
}

// native1 returns native method `name`, with signature `f`, with 1 parameter returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native1(name string, f fn (&Env, $O, $A) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), '', '', '', '', '']
		param_count: 1
		ret_code:    type_code.<R>()
	}
}

// native_void1 returns native method `name`, with signature `f`, with 1 parameter returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void1(name string, f fn (&Env, $O, $A), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), '', '', '', '', '']
		param_count: 1
		ret_code:    'V'
	}
}

// native2 returns native method `name`, with signature `f`, with 2 parameters returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native2(name string, f fn (&Env, $O, $A, $B) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), '', '', '', '']
		param_count: 2
		ret_code:    type_code.<R>()
	}
}

// native_void2 returns native method `name`, with signature `f`, with 2 parameters returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void2(name string, f fn (&Env, $O, $A, $B), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), '', '', '', '']
		param_count: 2
		ret_code:    'V'
	}
}

// native3 returns native method `name`, with signature `f`, with 3 parameters returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native3(name string, f fn (&Env, $O, $A, $B, $C) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), '', '', '']
		param_count: 3
		ret_code:    type_code.<R>()
	}
}

// native_void3 returns native method `name`, with signature `f`, with 3 parameters returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void3(name string, f fn (&Env, $O, $A, $B, $C), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), '', '', '']
		param_count: 3
		ret_code:    'V'
	}
}

// native4 returns native method `name`, with signature `f`, with 4 parameters returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native4(name string, f fn (&Env, $O, $A, $B, $C, $D) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), '', '']
		param_count: 4
		ret_code:    type_code.<R>()
	}
}

// native_void4 returns native method `name`, with signature `f`, with 4 parameters returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void4(name string, f fn (&Env, $O, $A, $B, $C, $D), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), '', '']
		param_count: 4
		ret_code:    'V'
	}
}

// native5 returns native method `name`, with signature `f`, with 5 parameters returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native5(name string, f fn (&Env, $O, $A, $B, $C, $D, $E) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), '']
		param_count: 5
		ret_code:    type_code.<R>()
	}
}

// native_void5 returns native method `name`, with signature `f`, with 5 parameters returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void5(name string, f fn (&Env, $O, $A, $B, $C, $D, $E), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), '']
		param_count: 5
		ret_code:    'V'
	}
}

// native6 returns native method `name`, with signature `f`, with 6 parameters returning `R`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native6(name string, f fn (&Env, $O, $A, $B, $C, $D, $E, $F) $R, c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), type_code.<F>()]
		param_count: 6
		ret_code:    type_code.<R>()
	}
}

// native_void6 returns native method `name`, with signature `f`, with 6 parameters returning `void`.
// NOTE: `c_fn` is `&void(f)`.
pub fn native_void6(name string, f fn (&Env, $O, $A, $B, $C, $D, $E, $F), c_fn &void) Native {
	return Native{
		name:        name
		c_fn:        c_fn
		param_codes: [type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), type_code.<F>()]
		param_count: 6
		ret_code:    'V'
	}
}
