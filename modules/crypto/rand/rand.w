// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$if @os.windows {
	bcrypt :: $system_library 'bcrypt'
	$c bcrypt {
		#include <windows.h>
		#include <bcrypt.h>
		$flag .ld -lbcrypt
	}

	fn bcrypt_gen_random(alg &void, buf &u8, len u32, flags u32) i32 $foreign bcrypt 'BCryptGenRandom'
} $else {
	libc :: $system_library 'libc'
	$c libc {
		#include <sys/types.h>
		#include <sys/random.h>
	}

	fn getrandom(buf &void, len usize, flags u32) isize $foreign libc

	fn getentropy(buf &void, len usize) int $foreign libc

	fn errno_location() &int $foreign libc '__errno_location'

	fn arc4random_buf(buf &void, len usize) $foreign libc
}

$load './prime.w'

c_eintr :: 4 // Linux `EINTR`
c_entropy_max :: 256 // max bytes of one `getentropy` call
c_bcrypt_use_system_preferred_rng :: u32(2) // `BCRYPT_USE_SYSTEM_PREFERRED_RNG`

// read reads cryptographically secure random bytes from the OS into `buf`.
pub fn read(buf []u8) ! {
	bytes :: &u8(buf.data)
	done := 0
	for done < buf.len {
		$if @os.android {
			// TODO: `getrandom` needs API level 28+ use `arc4random_buf` for now it should be in all...
			arc4random_buf(bytes, usize(buf.len))
			done = buf.len
		} $else $if @os.linux {
			got :: getrandom(bytes + isize(done), usize(buf.len - done), u32(0))
			if got < 0 {
				if *errno_location() == c_eintr {
					continue
				}
				return error('rand: getrandom failed')
			}
			done += int(got)
		} $else $if @os.windows {
			if bcrypt_gen_random(nil, bytes, u32(buf.len), c_bcrypt_use_system_preferred_rng) != 0 {
				return error('rand: BCryptGenRandom failed')
			}
			done = buf.len
		} $else {
			chunk :: int_min(buf.len - done, c_entropy_max)
			if getentropy(bytes + isize(done), usize(chunk)) != 0 {
				return error('rand: getentropy failed')
			}
			done += chunk
		}
	}
}
