// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

fn c_getenv(name &char) &char $foreign libc 'getenv'

fn c_setenv(name &char, value &char, overwrite int) int $foreign libc 'setenv'

fn c_unsetenv(name &char) int $foreign libc 'unsetenv'

// Windows C runtime w(ide)char environment
fn _wgetenv(name &u16) &u16 $foreign crt

fn _wputenv(s &u16) int $foreign crt

// getenv returns the value of the environment variable `key`, or `none` if the variable is not set.
pub fn getenv(key string, a mem.Allocator) ?string {
	$if @os.windows {
		s :: _wgetenv(key.to_wide())
		if s == nil {
			return none
		}
		return string_from_wide(s, a)
	} $else {
		s :: c_getenv(&char(key.str))
		if s == nil {
			return none
		}
		// NOTE: libc `getenv` requires the result be copied.
		return cstring_to_wstring(&u8(s), a)
	}
}

// getenv_or returns the value of the environment variable `key`, or a copy of `default_value` if the variable is not set.
pub fn getenv_or(key string, default_value string, a mem.Allocator) string {
	return getenv(key, a) or { default_value.clone(a) }
}

// issetenv returns `true` if the environment variable `key` is set, `false` otherwise.
pub fn issetenv(key string) bool {
	$if @os.windows {
		return _wgetenv(key.to_wide()) != nil
	} $else {
		return c_getenv(&char(key.str)) != nil
	}
}

// setenv sets the environment variable `name` to `value`.
// If `overwrite` is `false`, any existing `name` variable is left *unchanged*.
pub fn setenv(name string, value string, overwrite bool) int {
	$if @os.windows {
		// TODO: this allocates memory via the context... What to do? Should we expose `join` (as concat) and pass in an allocator from setenv??
		format :: '${name}=${value}'.to_wide()
		if overwrite {
			return _wputenv(format)
		}
		if !issetenv(name) {
			return _wputenv(format)
		}
		return -1
	} $else {
		ow :: if overwrite { 1 } else { 0 }
		return c_setenv(&char(name.str), &char(value.str), ow)
	}
}

// unsetenv clears the environment variable `name`.
pub fn unsetenv(name string) int {
	$if @os.windows {
		// TODO: this allocates memory via the context... What to do? Should we expose `join` (as concat) and pass in an allocator from setenv??
		return _wputenv('${name}='.to_wide())
	} $else {
		return c_unsetenv(&char(name.str))
	}
}

$if @os.windows {
	fn GetEnvironmentStringsW() &u16 $foreign kernel32

	fn FreeEnvironmentStringsW(penv &u16) int $foreign kernel32
}

c_environ :&&char: $foreign libc 'environ'

// environ returns a map of all the current environment variables.
// See: https://linux.die.net/man/5/environ for Unix platforms.
// See: https://docs.microsoft.com/bg-bg/windows/win32/api/processenv/nf-processenv-getenvironmentstrings
// for Windows OS.
pub fn environ(a mem.Allocator) #[string]string {
	// TODO how to declare Virtual C globals?
	// const C.environ &&char
	alloc :: __pick_allocator(a, context.@allocator)
	res := #[string]string{@allocator: alloc}
	$if @os.windows {
		estrings := GetEnvironmentStringsW()
		eline := ''
		// NOTE: W has no `for <init>; <cond>; {}` with an empty increment
		c := estrings
		for *c != 0 {
			eline = string_from_wide(c, alloc)
			eq_index := eline.index_u8(`=`)
			if eq_index > 0 {
				res[eline.substr(0, eq_index, alloc)] = eline.substr(eq_index + 1, int(eline.len), alloc)
			}
			c = c + eline.len + 1
		}
		FreeEnvironmentStringsW(estrings)
	} $else {
		start :: c_environ
		i := 0
		for {
			x := start[i]
			if x == nil {
				break
			}
			eline := cstring_to_wstring(&u8(x), alloc)
			eq_index := eline.index_u8(`=`)
			if eq_index > 0 {
				res[eline.substr(0, eq_index, alloc)] = eline.substr(eq_index + 1, int(eline.len), alloc)
			}
			i++
		}
	}
	return res
}
