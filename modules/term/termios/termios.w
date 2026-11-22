// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENCE

// Serves as more advanced input method
// based on the work of https://github.com/AmokHuginnsson/replxx

libtermios :: $system_library 'libc'
$c libtermios {
	#include <termios.h>
	#include <sys/ioctl.h>
	$flag .ld -lc
}

// https://github.com/lattera/glibc/blob/master/sysdeps/unix/sysv/linux/bits/termios.h

fn c_tcgetattr(fd i32, termios_p &void) i32 $foreign libtermios 'tcgetattr'

fn c_tcsetattr(fd i32, optional_actions i32, termios_p &void) i32 $foreign libtermios 'tcsetattr'

fn c_ioctl(fd i32, request u64, arg &void) i32 $foreign libtermios 'ioctl'

// TODO: read from `<termios.h>` / `<sys/ioctl.h>` (`C.BRKINT`, ...) ??
$if @os.macos || @os.ios {
	pub c_cclen :: 20
	pub c_brkint :: 0x00000002
	pub c_icrnl :: 0x00000100
	pub c_inpck :: 0x00000010
	pub c_istrip :: 0x00000020
	pub c_ixon :: 0x00000200
	pub c_cs8 :: 0x00000300
	pub c_echo :: 0x00000008
	pub c_icanon :: 0x00000100
	pub c_iexten :: 0x00000400
	pub c_isig :: 0x00000080
	pub c_vmin :: 16
	pub c_vtime :: 17
	pub c_tcsanow :: 0
	pub c_tcsadrain :: 1
	pub c_tiocgwinsz :: u64(0x40087468)
} $else {
	pub c_cclen :: 32
	pub c_brkint :: 0o0000002
	pub c_icrnl :: 0o0000400
	pub c_inpck :: 0o0000020
	pub c_istrip :: 0o0000040
	pub c_ixon :: 0o0002000
	pub c_cs8 :: 0o0000060
	pub c_echo :: 0o0000010
	pub c_icanon :: 0o0000002
	pub c_iexten :: 0o0100000
	pub c_isig :: 0o0000001
	pub c_vmin :: 6
	pub c_vtime :: 5
	pub c_tcsanow :: 0
	pub c_tcsadrain :: 1
	pub c_tiocgwinsz :: u64(0x5413)
}

// Termios stores the terminal options.
// NOTE: laid out like the C `struct termios` it is passed as, `tcflag_t`/`speed_t` are `unsigned int` on Linux and `unsigned long` on macOS
$if @os.macos || @os.ios {
	pub struct Termios {
		c_iflag  u64
		c_oflag  u64
		c_cflag  u64
		c_lflag  u64
		c_cc     [20]u8
		c_ispeed u64
		c_ospeed u64
	}
} $else {
	pub struct Termios {
		c_iflag  u32
		c_oflag  u32
		c_cflag  u32
		c_lflag  u32
		c_line   u8
		c_cc     [32]u8
		c_ispeed u32
		c_ospeed u32
	}
}

// flag provides a termios flag of the correct size
// for the underlying C.termios structure
@[inline]
pub fn flag(value int) int {
	return value
}

// invert is a platform dependant way to bitwise NOT (~) TcFlag
// as its length varies across platforms
@[inline]
pub fn invert(value int) int {
	return ~value
}

// tcgetattr is an unsafe wrapper around C.termios and keeps its semantic
@[inline]
pub fn tcgetattr(fd int, termios_p &Termios) int {
	return int(c_tcgetattr(i32(fd), termios_p))
}

// tcsetattr is an unsafe wrapper around C.termios and keeps its semantic
@[inline]
pub fn tcsetattr(fd int, optional_actions int, termios_p &Termios) int {
	return int(c_tcsetattr(i32(fd), i32(optional_actions), termios_p))
}

// ioctl is an unsafe wrapper around C.ioctl and keeps its semantic
@[inline]
pub fn ioctl(fd int, request u64, arg &void) int {
	return int(c_ioctl(i32(fd), request, arg))
}

// set_state applies the flags in the `new_state` to the descriptor `fd`.
pub fn set_state(fd int, new_state Termios) int {
	x := new_state
	return tcsetattr(0, c_tcsanow, &x)
}

// disable_echo disables echoing characters as they are typed, when that Termios state is later set with termios.set_state(fd,t).
pub fn (t &Termios) disable_echo() {
	t.c_lflag = t.c_lflag & u32(invert(c_echo))
}
