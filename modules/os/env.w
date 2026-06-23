// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

fn c_getenv(name &char) &char $foreign libc 'getenv'

fn c_setenv(name &char, value &char, overwrite int) int $foreign libc 'setenv'

fn c_unsetenv(name &char) int $foreign libc 'unsetenv'

// Windows C runtime w(ide)char environment
fn _wgetenv(name &u16) &u16 $foreign crt

fn _wputenv(s &u16) int $foreign crt

// getenv returns the `string` value of the environment variable named by `key`.
// If the variable is not set, it returns an empty string `''`.
fn getenv(key string, a mem.Allocator) string {
  return getenv_opt(key, a) or { '' }
}

// getenv_opt returns the value of the environment variable named by `key`,
// or `none` if the variable is not set.
fn getenv_opt(key string, a mem.Allocator) ?string {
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
    // Note: libc `getenv` requires the result be copied.
    return cstring_to_wstring(&u8(s), a)
  }
}

// setenv sets the environment variable `name` to `value`.
// If `overwrite` is `false`, any existing `name` variable is left *unchanged*.
fn setenv(name string, value string, overwrite bool) int {
  $if @os.windows {
    format :: (name + '=' + value).to_wide()
    if overwrite {
      return _wputenv(format)
    }
    if getenv(name, context.allocator).len == 0 {
      return _wputenv(format)
    }
    return -1
  } $else {
    ow :: if overwrite { 1 } else { 0 }
    return c_setenv(&char(name.str), &char(value.str), ow)
  }
}

// unsetenv clears the environment variable `name`.
fn unsetenv(name string) int {
  $if @os.windows {
    return _wputenv((name + '=').to_wide())
  } $else {
    return c_unsetenv(&char(name.str))
  }
}
