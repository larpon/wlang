// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import time

// Unix (libc)
fn c_access(path &char, mode int) int $foreign libc 'access'

fn c_mkdir(path &char, mode u32) int $foreign libc 'mkdir'

fn c_getuid() int $foreign libc 'getuid'

fn c_getpid() int $foreign libc 'getpid'

fn c_remove(path &char) int $foreign libc 'remove'

fn c_rmdir(path &char) int $foreign libc 'rmdir'

fn c_rename(old_path &char, new_path &char) int $foreign libc 'rename'

fn c_stat(path &char, buf &void) int $foreign libc 'stat'

fn c_lstat(path &char, buf &void) int $foreign libc 'lstat'

// c_stat_inode64 is `stat` on amd64 macOS, the symbol `<sys/stat.h>` binds. It fills `struct stat` with 64-bit `ino_t`,
// symbol `stat` uses the old layout with 32-bit `ino_t`.
fn c_stat_inode64(path &char, buf &void) int $foreign libc 'stat$INODE64'

// c_lstat_inode64 is `lstat` on amd64 macOS, see `c_stat_inode64`.
fn c_lstat_inode64(path &char, buf &void) int $foreign libc 'lstat$INODE64'

fn c_symlink(origin &char, link_path &char) int $foreign libc 'symlink'

// c_syscall_path_buf is `syscall(nr, path, buf)`, used for `stat64`/`lstat64` on 32-bit Linux. Old glibc (< 2.33)
// exports no `stat` symbol for the VM, and the C backend's `_FILE_OFFSET_BITS` (`os.w`) layout must match the VM's.
fn c_syscall_path_buf(nr isize, path &char, buf &void) isize $foreign libc 'syscall'

// `SYS_stat64`/`SYS_lstat64` (the same on 32-bit ARM EABI and i386)
c_sys_stat64 :: 195
c_sys_lstat64 :: 196

fn c_realpath(path &char, resolved &char) &char $foreign libc 'realpath'

fn c_getcwd(buf &char, size usize) &char $foreign libc 'getcwd'

fn c_readlink(path &char, buf &char, size usize) isize $foreign libc 'readlink'

fn c_open(path &char, flags int, mode u32) int $foreign libc 'open'

fn c_write(fd int, buf &void, n usize) isize $foreign libc 'write'

fn c_close(fd int) int $foreign libc 'close'

fn c_chmod(path &char, mode u32) int $foreign libc 'chmod'

fn c_chdir(path &char) int $foreign libc 'chdir'

$if @os.macos {
	$c libc {
		#include <libproc.h>
	}

	fn proc_pidpath(pid int, buf &void, size u32) int $foreign libc
}

$if @os.freebsd || @os.openbsd {
	fn sysctl(name &int, namelen u32, oldp &void, oldlenp &usize, newp &void, newlen usize) int $foreign libc
}

$if !@os.windows {
	$c libc {
		#include <dirent.h>
	}
}

fn c_opendir(path &char) &void $foreign libc 'opendir'

fn c_readdir(dir &void) &void $foreign libc 'readdir'

// c_opendir_inode64 is `opendir` on amd64 macOS for `c_readdir_inode64`.
fn c_opendir_inode64(path &char) &void $foreign libc 'opendir$INODE64'

// c_readdir_inode64 is `readdir` on amd64 macOS, the symbol `<dirent.h>` binds. It returns `struct dirent` with 64-bit
// `ino_t`.
fn c_readdir_inode64(dir &void) &void $foreign libc 'readdir$INODE64'

// c_readdir64 is the VM's `readdir` on 32-bit Linux: the C backend's `readdir` is `readdir64`
// (`_FILE_OFFSET_BITS` and `<dirent.h>`), and both have to read the same `struct dirent64` layout.
fn c_readdir64(dir &void) &void $foreign libc 'readdir64'

// __readdir returns the next `struct dirent` (`struct dirent64` on 32-bit Linux) of `dir`, or `nil`.
fn __readdir(dir &void) &void {
	$if @os.linux && (@arch.arm32 || @arch.i386) && !@backend.c {
		return c_readdir64(dir)
	}
	$if @os.macos && @arch.amd64 {
		return c_readdir_inode64(dir)
	}
	return c_readdir(dir)
}

// __opendir returns the C `DIR` of folder `path` for `__readdir`, or `nil`.
fn __opendir(path &char) &void {
	$if @os.macos && @arch.amd64 {
		return c_opendir_inode64(path)
	}
	return c_opendir(path)
}

// __stat calls C's `stat` (`lstat` if `follow_links` is `false`) and returns its result.
fn __stat(path &char, buf &void, follow_links bool) int {
	$if @os.linux && (@arch.arm32 || @arch.i386) {
		nr :: if follow_links { c_sys_stat64 } else { c_sys_lstat64 }
		return int(c_syscall_path_buf(isize(nr), path, buf))
	}
	$if @os.macos && @arch.amd64 {
		if follow_links {
			return c_stat_inode64(path, buf)
		}
		return c_lstat_inode64(path, buf)
	}
	if follow_links {
		return c_stat(path, buf)
	}
	return c_lstat(path, buf)
}

fn c_closedir(dir &void) int $foreign libc 'closedir'

// Windows C runtime (msvcrt)
fn _waccess(path &u16, mode int) int $foreign crt

fn _wmkdir(path &u16) int $foreign crt

fn _getpid() int $foreign crt

fn _wremove(path &u16) int $foreign crt

fn _wrmdir(path &u16) int $foreign crt

fn _wrename(old_path &u16, new_path &u16) int $foreign crt

fn _wstat64(path &u16, buf &void) int $foreign crt

fn _wgetcwd(buf &u16, size int) &u16 $foreign crt

fn _wchdir(path &u16) int $foreign crt

$if @os.windows {
	fn GetLongPathNameW(short &u16, long &u16, len u32) u32 $foreign kernel32

	fn CopyFileW(src &u16, dst &u16, fail_if_exists bool) int $foreign kernel32

	fn CreateFileW(name &u16, access u32, share u32, sa &void, disp u32, flags u32, template &void) &void $foreign kernel32

	fn GetFinalPathNameByHandleW(file &void, path &u16, len u32, flags u32) u32 $foreign kernel32

	fn GetFullPathNameW(name &u16, len u32, buf &u16, part &&u16) u32 $foreign kernel32

	fn CloseHandle(h &void) int $foreign kernel32

	fn GetModuleFileNameW(module &void, name &u16, size u32) u32 $foreign kernel32

	fn GetFileAttributesW(name &u16) u32 $foreign kernel32

	fn FindFirstFileW(pattern &u16, data &void) &void $foreign kernel32

	fn FindNextFileW(handle &void, data &void) int $foreign kernel32

	fn FindClose(handle &void) int $foreign kernel32

	fn CreateSymbolicLinkW(link_path &u16, origin &u16, flags u32) u8 $foreign kernel32
}

c_symbolic_link_flag_directory :: u32(0x1) // `SYMBOLIC_LINK_FLAG_DIRECTORY`
c_symbolic_link_flag_allow_unprivileged_create :: u32(0x2) // `SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE`

// `access` mode test only for the existence of a path (C `F_OK`)
c_f_ok :: 0
// `access` mode test for read permission on a path (C `R_OK`)
c_r_ok :: 4
// `access` mode test for execute permission on a path (C `X_OK`)
c_x_ok :: 1

// `stat` platform layout
c_stat_buf_size :: 256
c_stat_mode_offset :: $if @os.macos || @os.ios || @os.wasm32_emcc {
	4 // dev_t st_dev (i32/u32) precedes mode_t st_mode (u16)
} $else $if @os.windows {
	6 // _dev_t (u32) + _ino_t (u16) precede st_mode (u16)
} $else $if @arch.arm64 || @arch.arm32 || @arch.i386 {
	16 // st_mode offset in the generic (arm64) layout and the kernel's 32-bit `struct stat64`
} $else {
	24 // st_dev + st_ino + st_nlink (u64 each) precede st_mode
}

// c_stat_size_offset is the byte offset of the file size in C's `struct stat`
c_stat_size_offset :: $if @os.macos || @os.ios {
	96 // st_size after the 4 timespecs
} $else $if @os.windows {
	24 // `_stat64` st_size
} $else $if @os.wasm32_emcc {
	24 // st_size (musl, 32 bit)
} $else $if @arch.arm32 {
	48 // st_size of the kernel's `struct stat64`
} $else $if @arch.i386 {
	44 // st_size of the kernel's `struct stat64` (i386 aligns its `u64` fields to 4 bytes)
} $else {
	48 // st_size (x86_64 and generic arm64 layout)
}

// c_stat_mtime_offset is the byte offset of the modification time seconds in C's `struct stat`
c_stat_mtime_offset :: $if @os.macos || @os.ios {
	48 // st_mtimespec.tv_sec
} $else $if @os.windows {
	40 // `_stat64` st_mtime
} $else $if @os.wasm32_emcc {
	56 // st_mtim.tv_sec (musl, 32 bit)
} $else $if @arch.arm64 {
	88 // st_mtim.tv_sec (generic layout)
} $else $if @arch.arm32 {
	80 // st_mtime of the kernel's `struct stat64` (32-bit `time_t`)
} $else $if @arch.i386 {
	72 // st_mtime of the kernel's `struct stat64` (i386 aligns its `u64` fields to 4 bytes)
} $else {
	88 // st_mtim.tv_sec (x86_64 layout)
}

// c_dirent_name_offset is used for `readdir` / `d_name` byte offset in C's `struct dirent`
c_dirent_name_offset :: $if @os.macos || @os.ios {
	21 // d_ino (u64) + d_seekoff (u64) + d_reclen (u16) + d_namlen (u16) + d_type (u8)
} $else $if @os.freebsd || @os.openbsd {
	24 // d_fileno (u64) + d_off (u64) + d_reclen (u16) + d_type (u8) + padding and d_namlen
} $else $if @arch.arm32 || @arch.i386 {
	19 // `struct dirent64`: d_ino (u64) + d_off (u64) + d_reclen (u16) + d_type (u8)
} $else {
	19 // d_ino (u64) + d_off (u64) + d_reclen (u16) + d_type (u8)
}

// `FindFirstFileW` C's `WIN32_FIND_DATAW` size and the byte offset of `cFileName`
c_win32_find_data_size :: 640
c_win32_find_name_offset :: 44 // dwFileAttributes (u32) + 3 FILETIME (u64) + 4 DWORD (u32)

// TODO: needs a C header parser:
// C `<sys/stat.h>` filetype mask and bits (`S_IFMT`, `S_IFDIR`, ...) seemingly the same on all supported OSes
c_s_ifmt :: 0xf000
c_s_ififo :: 0x1000
c_s_ifchr :: 0x2000
c_s_ifdir :: 0x4000
c_s_ifblk :: 0x6000
c_s_ifreg :: 0x8000
c_s_iflnk :: 0xa000
c_s_ifsock :: 0xc000

pub enum FileKind {
	regular
	directory
	symlink
	fifo // named pipe
	socket
	char_device
	block_device
}

fn (k FileKind) mode_bits() u16 {
	return match k {
		.regular { u16(c_s_ifreg) }
		.directory { u16(c_s_ifdir) }
		.symlink { u16(c_s_iflnk) }
		.fifo { u16(c_s_ififo) }
		.socket { u16(c_s_ifsock) }
		.char_device { u16(c_s_ifchr) }
		.block_device { u16(c_s_ifblk) }
	}
}

// Path (byte) constants
c_slash :: u8(47) // '/'
c_backslash :: u8(92) // '\'
c_dot :: u8(46) // '.'
c_tilde :: u8(126) // '~'
c_colon :: u8(58) // ':'

// c_path_separator is the platform directory separator
pub c_path_separator :: $if @os.windows {
	'\\'
} $else {
	'/'
}

// null_device is the platform file device for discarding reads and writes
pub null_device :: $if @os.windows {
	'NUL'
} $else {
	'/dev/null'
}

// `real_path` buffer sizes
c_max_path_len :: 4096
c_max_path_buffer_size :: $if @os.windows {
	2 * 4096 // wide-char buffer
} $else {
	4096
}

// getuid returns the user ID of the calling process (`0` on Windows)
@[inline]
pub fn getuid() int {
	$if @os.windows {
		return 0
	} $else {
		return c_getuid()
	}
}

// user_os returns the name of the OS this program is built for (`linux`, `windows`, ...), or `unknown`.
pub fn user_os() string {
	$if @os.linux {
		return 'linux'
	} $else $if @os.windows {
		return 'windows'
	} $else $if @os.macos {
		return 'macos'
	} $else $if @os.freebsd {
		return 'freebsd'
	} $else $if @os.openbsd {
		return 'openbsd'
	} $else $if @os.android {
		return 'android'
	} $else $if @os.ios {
		return 'ios'
	} $else $if @os.wasm32_emcc {
		return 'wasm32_emcc'
	}
	return 'unknown'
}

// getpid returns the OS process ID of the process where this function is called in.
@[inline]
pub fn getpid() int {
	$if @os.windows {
		return _getpid()
	} $else {
		return c_getpid()
	}
}

// exists returns `true` if `path` exists (a file, directory or link).
// NOTE: `a` is currently only needed on Windows platforms
pub fn exists(path string, a mem.Allocator) bool {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		return _waccess(path.to_wide(allocator: alloc), c_f_ok) != -1
	} $else {
		return c_access(&char(path.str), c_f_ok) != -1
	}
}

// __stat_mode returns the `st_mode` filetype bits for `path`, or `none` if it can not be stat'd.
fn __stat_mode(path string, follow_links bool, a mem.Allocator) ?u16 {
	alloc :: __pick_allocator(a, context.@allocator)
	buf :: alloc.alloc(u64(c_stat_buf_size))
	r := 0
	$if @os.windows {
		r = _wstat64(path.to_wide(allocator: alloc), buf)
	} $else {
		r = __stat(&char(path.str), buf, follow_links)
	}
	if r != 0 {
		alloc.free(buf)
		return none
	}
	pmode :: &u16(&u8(buf) + c_stat_mode_offset)
	mode :: pmode[0]
	alloc.free(buf)
	return mode
}

// file_last_mod_unix returns the "last modified" time stamp of file in `path`, or `0` if it can not be stat'd.
pub fn file_last_mod_unix(path string, a mem.Allocator) i64 {
	alloc :: __pick_allocator(a, context.@allocator)
	buf :: alloc.alloc(u64(c_stat_buf_size))
	r := 0
	$if @os.windows {
		r = _wstat64(path.to_wide(allocator: alloc), buf)
	} $else {
		r = __stat(&char(path.str), buf, true)
	}
	if r != 0 {
		alloc.free(buf)
		return 0
	}
	$if @arch.arm32 || @arch.i386 {
		ptime32 :: &i32(&u8(buf) + c_stat_mtime_offset)
		mtime32 :: i64(ptime32[0])
		alloc.free(buf)
		return mtime32
	}
	ptime :: &i64(&u8(buf) + c_stat_mtime_offset)
	mtime :: ptime[0]
	alloc.free(buf)
	return mtime
}

// file_size returns the size in bytes, of the file located in `path`.
// If an error occurs it returns 0.
// Note that use of this on symbolic links on Windows returns always 0.
pub fn file_size(path string, a mem.Allocator) u64 {
	alloc :: __pick_allocator(a, context.@allocator)
	buf :: alloc.alloc(u64(c_stat_buf_size))
	r := 0
	$if @os.windows {
		r = _wstat64(path.to_wide(allocator: alloc), buf)
	} $else {
		r = __stat(&char(path.str), buf, true)
	}
	if r != 0 {
		eprintln('os.file_size() Cannot determine file-size: ${posix_get_error_msg(*errno_ptr(), context.temp_allocator)}'@temp)
		alloc.free(buf)
		return 0
	}
	psize :: &u64(&u8(buf) + c_stat_size_offset)
	size :: psize[0]
	alloc.free(buf)
	return size
}

// is_fs_kind returns `true` if `path` is a file system entry type `kind`.
// NOTE: Symbolic links are followed *except* when `kind` is `.symlink`
pub fn is_fs_kind(path string, kind FileKind, a mem.Allocator) bool {
	mode :: __stat_mode(path, kind != .symlink, a) or {
		return false
	}
	return (mode & u16(c_s_ifmt)) == kind.mode_bits()
}

// is_dir returns `true` if `path` is a directory.
pub fn is_dir(path string, a mem.Allocator) bool {
	return is_fs_kind(path, .directory, a)
}

// is_file returns a `bool` indicating whether the given `path` is a file.
pub fn is_file(path string, a mem.Allocator) bool {
	return exists(path, a) && !is_dir(path, a)
}

// is_link returns `true` if `path` is a symbolic link.
pub fn is_link(path string, a mem.Allocator) bool {
	return is_fs_kind(path, .symlink, a)
}

// is_readable returns `true` if `path` is readable.
// Warning: `is_readable()` is known to cause a TOCTOU vulnerability when used incorrectly.
// NOTE: `a` is currently only needed on Windows platforms
pub fn is_readable(path string, a mem.Allocator) bool {
	$if @os.windows {
		alloc :: __pick_allocator(a, context.@allocator)
		p :: path.replace('/', '\\', alloc)
		wp :: p.to_wide(allocator: alloc)
		res :: _waccess(wp, c_r_ok) != -1
		alloc.free(wp)
		alloc.free(p.str)
		return res
	} $else {
		return c_access(&char(path.str), c_r_ok) != -1
	}
}

// __is_separator returns `true` if `c` is a path separator (slash or backslash).
fn __is_separator(c u8) bool {
	return c == c_slash || c == c_backslash
}

// __normalize_drive_letter uppercases a lowercase Windows drive letter in-place (`c:\` -> `C:\`).
// (lowercase drive in `%PATH%` is not recognized by cmd.exe).
// __normalize_drive_letter is a no-op on *nix.
fn __normalize_drive_letter(path string) {
	$if @os.windows {
		if int(path.len) > 2 && path.str[0] >= u8(97) && path.str[0] <= u8(122) && path.str[1] == c_colon
			&& path.str[2] == c_backslash {
			path.str[0] = path.str[0] - u8(32)
		}
	}
}

// real_path returns the absolute (symlinks resolved) path of `path` (allocated via `a`).
// NOTE: real_path returns a *copy* of `path` when it can not be resolved.
pub fn real_path(path string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf :: alloc.alloc(u64(c_max_path_buffer_size))
	res := path.clone(alloc)
	$if @os.windows {
		pfull :: &u16(buf)
		fpath_wide :: path.to_wide(allocator: alloc)
		file :: CreateFileW(fpath_wide, u32(0x80000000), u32(1), nil, u32(3), u32(0x80), nil)
		if usize(file) != usize(i64(-1)) {
			final_len :: GetFinalPathNameByHandleW(file, pfull, u32(c_max_path_buffer_size), u32(0))
			CloseHandle(file)
			if final_len < u32(c_max_path_buffer_size) && final_len != 0 {
				rt :: string_from_wide2(pfull, int(final_len), alloc)
				// strip the `\\?\` prefix that GetFinalPathNameByHandleW prepends
				alloc.free(res.str)
				res = rt.substr(4, int(rt.len), alloc)
				alloc.free(rt.str)
			}
		} else {
			ret :: GetFullPathNameW(fpath_wide, u32(c_max_path_len), pfull, nil)
			if ret != 0 {
				alloc.free(res.str)
				res = string_from_wide(pfull, alloc)
			}
		}
		alloc.free(fpath_wide)
	} $else {
		ret :: c_realpath(&char(path.str), &char(buf))
		if ret != nil {
			alloc.free(res.str)
			res = cstring_to_wstring(&u8(buf), alloc)
		}
	}
	alloc.free(buf)
	__normalize_drive_letter(res)
	return res
}

// getwd returns the absolute path of the current directory (allocated via `a`), or `''` on failure.
pub fn getwd(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf :: alloc.alloc(u64(c_max_path_buffer_size))
	res := ''
	$if @os.windows {
		if _wgetcwd(&u16(buf), c_max_path_len) != nil {
			res = string_from_wide(&u16(buf), alloc)
		}
	} $else {
		if c_getcwd(&char(buf), usize(c_max_path_buffer_size)) != nil {
			res = cstring_to_wstring(&u8(buf), alloc)
		}
	}
	alloc.free(buf)
	return res
}

// chdir changes the current working directory to the new directory in `path`.
pub fn chdir(path string) ! {
	ret :: $if @os.windows {
		_wchdir(path.to_wide(allocator: context.temp_allocator))
	} $else {
		c_chdir(&char(path.str))
	}
	if ret == -1 {
		cerror :: *errno_ptr()
		return error(posix_get_error_msg(cerror, context.error_allocator), code: cerror)
	}
}

// wd_at_startup is the working directory of the process at startup.
pub wd_at_startup :: getwd(mem.default_allocator())

// is_abs_path returns `true` if `path` is absolute.
pub fn is_abs_path(path string) bool {
	if path.len == 0 {
		return false
	}
	$if @os.windows {
		return __is_unc_path(path) || __is_drive_rooted(path) || __is_normal_path(path)
	}
	return path.str[0] == c_slash
}

// abs_path joins the current working directory with the given `path` (if the `path` is relative), and returns the absolute path representation (allocated via `a`).
pub fn abs_path(path string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	t := arena.allocator()
	wd :: getwd(t)
	if path.len == 0 {
		return wd.clone(alloc)
	}
	npath :: norm_path(path, t)
	if npath == '.' {
		return wd.clone(alloc)
	}
	if !is_abs_path(npath) {
		return norm_path('${wd}${c_path_separator}${npath}'@(t), alloc)
	}
	return npath.clone(alloc)
}

// __has_drive_letter returns `true` if `path` starts with a drive letter and a colon (`C:`).
fn __has_drive_letter(path string) bool {
	if path.len < 2 {
		return false
	}
	c :: path.str[0] | u8(32)
	return c >= u8(97) && c <= u8(122) && path.str[1] == c_colon
}

// __starts_w_slash_slash returns `true` if `path` starts with two separators.
fn __starts_w_slash_slash(path string) bool {
	return path.len >= 2 && __is_separator(path.str[0]) && __is_separator(path.str[1])
}

// __is_drive_rooted returns `true` if `path` starts with a drive letter followed by a separator (`C:\`).
fn __is_drive_rooted(path string) bool {
	return path.len >= 3 && __has_drive_letter(path) && __is_separator(path.str[2])
}

// __is_normal_path returns `true` if `path` is NOT a network or Windows device path.
fn __is_normal_path(path string) bool {
	plen :: int(path.len)
	if plen == 0 {
		return false
	}
	return (plen == 1 && __is_separator(path.str[0])) || (plen >= 2 && __is_separator(path.str[0]) && !__is_separator(path.str[1]))
}

// __is_unc_path returns `true` if `path` is a UNC path (`\\server\share`).
fn __is_unc_path(path string) bool {
	return __win_volume_len(path) >= 5 && __starts_w_slash_slash(path)
}

// __win_volume_len returns the length of the leading volume name of a Windows `path` (`0` on *nix).
fn __win_volume_len(path string) int {
	$if !@os.windows {
		return 0
	}
	plen :: int(path.len)
	if plen < 2 {
		return 0
	}
	if __has_drive_letter(path) {
		return 2
	}
	// its UNC path / DOS device path?
	if plen >= 5 && __starts_w_slash_slash(path) && !__is_separator(path.str[2]) {
		i := 3
		for i < plen {
			if __is_separator(path.str[i]) {
				if i + 1 >= plen || __is_separator(path.str[i + 1]) {
					break
				}
				i++
				for i < plen {
					if __is_separator(path.str[i]) {
						return i
					}
					i++
				}
				return i
			}
			i++
		}
	}
	return 0
}

// __is_slash returns `true` if `b` is a path separator, `/` and on Windows also `\`.
fn __is_slash(b u8) bool {
	$if @os.windows {
		return b == c_slash || b == c_backslash
	}
	return b == c_slash
}

// __is_curr_dir_ref returns `true` if the 3 bytes are a reference to the current directory (`.`), `-1` is no byte.
fn __is_curr_dir_ref(byte_one int, byte_two int, byte_three int) bool {
	if byte_two != int(c_dot) {
		return false
	}
	return (byte_one < 0 || __is_slash(u8(byte_one))) && (byte_three < 0 || __is_slash(u8(byte_three)))
}

// __clean_path returns `path` without repeated separators, references to the current directory (`.`) and
// a trailing separator, with forward slashes turned into back slashes on Windows.
fn __clean_path(path string, a mem.Allocator) string {
	n :: int(path.len)
	buf := []u8{cap: n, @allocator: a}
	i := 0
	for i < n {
		curr :: path.str[i]
		back :: if i > 0 { int(path.str[i - 1]) } else { -1 }
		peek :: if i + 1 < n { int(path.str[i + 1]) } else { -1 }
		// skip the separator if the last byte was a separator
		if back != -1 && __is_slash(u8(back)) && __is_slash(curr) {
			i++
			continue
		}
		// skip a reference to the current directory, and the separator after it
		if __is_curr_dir_ref(back, int(curr), peek) {
			if peek != -1 && __is_slash(u8(peek)) {
				i++
			}
			i++
			continue
		}
		$if @os.windows {
			if curr == c_slash {
				buf << c_backslash
				i++
				continue
			}
		}
		buf << curr
		i++
	}
	end := buf.len
	if end > 1 && __is_slash(buf[end - 1]) {
		end--
	}
	return buf.slice_view(0, end).bytestr(a)
}

// norm_path returns `path` normalized: backlinks (`..`) resolved, forward slashes turned into back slashes on
// Windows and references to the current directory (`.`), repeated and trailing separators removed.
pub fn norm_path(path string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	if path.len == 0 {
		return '.'.clone(alloc)
	}
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	t := arena.allocator()
	rooted :: is_abs_path(path)
	volume_len :: __win_volume_len(path)
	volume := path.substr(0, volume_len, t)
	if volume_len != 0 && volume.contains('/') {
		volume = volume.replace('/', c_path_separator, t)
	}
	cpath :: __clean_path(path.substr(volume_len, int(path.len), t), t)
	if cpath.len == 0 && volume_len == 0 {
		return '.'.clone(alloc)
	}
	spath :: cpath.split(c_path_separator, t)
	if '..' !in spath {
		return '${volume}${cpath}'@(alloc)
	}
	// resolve backlinks (..), the kept parts are collected last to first
	kept := []string{cap: spath.len, @allocator: t}
	backlink_count := 0
	for i := spath.len - 1; i >= 0; i-- {
		part :: spath[i]
		if part.len == 0 {
			continue
		}
		if part == '..' {
			backlink_count++
			continue
		}
		if backlink_count != 0 {
			backlink_count--
			continue
		}
		kept << part
	}
	new_path := []string{cap: kept.len, @allocator: t}
	for i := kept.len - 1; i >= 0; i-- {
		new_path << kept[i]
	}
	res := if rooted { c_path_separator } else { '' }
	// append backlink(s) to the path if backtracking is not possible and the path is not rooted
	if backlink_count != 0 && !rooted {
		for i in 0..backlink_count {
			res = '${res}..'@(t)
			if new_path.len == 0 && i == backlink_count - 1 {
				break
			}
			res = '${res}${c_path_separator}'@(t)
		}
	}
	res = '${res}${new_path.join(c_path_separator, t)}'@(t)
	if res.len == 0 {
		if volume_len != 0 {
			return volume.clone(alloc)
		}
		if !rooted {
			return '.'.clone(alloc)
		}
		return c_path_separator.clone(alloc)
	}
	return '${volume}${res}'@(alloc)
}

// MkdirParams is the config for `mkdir` / `mkdir_all`. Being `@[params]`, both `mode` and the
// `allocator` may be omitted at the call site (e.g. `mkdir('x')`, `mkdir('x', mode: 0o700)`).
@[params]
pub struct MkdirParams {
	mode      u32 = 0o777 // NOTE:: mode is affected by the process' umask
	allocator mem.Allocator
}

// mkdir creates the single directory `path` (with `params.mode`).
// mkdir returns an error on failure.
pub fn mkdir(path string, params MkdirParams) ! {
	if path == '.' {
		return
	}
	alloc :: __pick_allocator(params.allocator, context.@allocator)
	apath := real_path(path, alloc)
	defer {
		alloc.free(apath.str)
	}
	$if @os.windows {
		if _wmkdir(apath.to_wide(allocator: alloc)) != 0 {
			return error('mkdir failed for "${apath}"'@error)
		}
	} $else {
		if c_mkdir(&char(apath.str), params.mode) != 0 {
			return error(posix_get_error_msg(errno_ptr()[0], alloc))
		}
	}
}

// mkdir_all creates a valid full path of all directories given in `path` (with `params.mode`).
pub fn mkdir_all(path string, params MkdirParams) ! {
	alloc :: __pick_allocator(params.allocator, context.@allocator)
	if exists(path, alloc) {
		if is_dir(path, alloc) {
			return
		}
		return error('path "${path}" already exists, and is not a folder'@error)
	}
	n :: int(path.len)
	i := 1 // skip a leading separator so the root is not created on its own
	if n > 2 && path.str[1] == `:` && __is_separator(path.str[2]) {
		i = 3 // skip Windows drive letter (`C:\`)
	}
	for i <= n {
		if i == n || __is_separator(path.str[i]) {
			prefix := path.substr(0, i, alloc)
			defer {
				alloc.free(prefix.str)
			}
			if !(exists(prefix, alloc) && is_dir(prefix, alloc)) {
				mkdir(prefix, params)!
			}
		}
		i = i + 1
	}
}

// rm removes (deletes) the file located at `path`.
// rm returns an error if the file could not be removed.
pub fn rm(path string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		if _wremove(path.to_wide(allocator: alloc)) != 0 {
			return error('rm failed for "${path}"'@error)
		}
	} $else {
		if c_remove(&char(path.str)) != 0 {
			return error(posix_get_error_msg(errno_ptr()[0], alloc))
		}
	}
}

// symlink creates a symbolic link at `link_path` that points to `origin`.
// symlink returns an error if link can not be created
pub fn symlink(origin string, link_path string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		flags := c_symbolic_link_flag_allow_unprivileged_create
		if is_dir(origin, alloc) {
			flags |= c_symbolic_link_flag_directory
		}
		if CreateSymbolicLinkW(link_path.to_wide(allocator: alloc), origin.to_wide(allocator: alloc), flags) == 0 {
			return error('symlink failed for "${link_path}"'@error)
		}
	} $else {
		if c_symlink(&char(origin.str), &char(link_path.str)) != 0 {
			return error(posix_get_error_msg(errno_ptr()[0], context.error_allocator))
		}
	}
}

// ls returns a list of names (not paths) of the entries in the directory `path`. `.` and `..` is *excluded*.
// the returned array + strings in the array is allocated via `a`.
pub fn ls(path string, a mem.Allocator) ![]string {
	alloc :: __pick_allocator(a, context.@allocator)
	if path == '' {
		return error('ls expects a folder, not an empty string')
	}
	res := []string{@allocator: alloc}
	$if @os.windows {
		pattern :: join_path_single(path, '*', alloc)
		data :: alloc.alloc(u64(c_win32_find_data_size))
		handle :: FindFirstFileW(pattern.to_wide(allocator: alloc), data)
		if usize(handle) == usize(i64(-1)) {
			alloc.free(data)
			return error('ls cannot open the folder "${path}"'@error)
		}
		for {
			name :: &u16(&u8(data) + c_win32_find_name_offset)
			if !__is_dot_entry_wide(name) {
				res << string_from_wide(name, alloc)
			}
			if FindNextFileW(handle, data) == 0 {
				break
			}
		}
		FindClose(handle)
		alloc.free(data)
	} $else {
		handle :: __opendir(&char(path.str))
		if handle == nil {
			return error('ls cannot open the folder "${path}"'@error)
		}
		for {
			ent :: __readdir(handle)
			if ent == nil {
				break
			}
			name :: &u8(ent) + c_dirent_name_offset
			if !__is_dot_entry(name) {
				res << cstring_to_wstring(name, alloc)
			}
		}
		c_closedir(handle)
	}
	return res
}

// __is_dot_entry returns `true` if the C string `name` is `.` or `..`.
fn __is_dot_entry(name &u8) bool {
	if name[0] != c_dot {
		return false
	}
	return name[1] == u8(0) || (name[1] == c_dot && name[2] == u8(0))
}

// __is_dot_entry_wide returns `true` if the UTF-16 C string `name` is `.` or `..`.
fn __is_dot_entry_wide(name &u16) bool {
	dot :: u16(c_dot)
	if name[0] != dot {
		return false
	}
	return name[1] == u16(0) || (name[1] == dot && name[2] == u16(0))
}

// rmdir removes (deletes) directory `path` if it is empty, it returns an error otherwise.
pub fn rmdir(path string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		if _wrmdir(path.to_wide(allocator: alloc)) != 0 {
			return error('rmdir failed for "${path}"'@error)
		}
	} $else {
		if c_rmdir(&char(path.str)) != 0 {
			return error(posix_get_error_msg(errno_ptr()[0], alloc))
		}
	}
}

// rmdir_all removes (deletes) directory `path` recursively.
// If an error is encountered for one entry `rmdir_all` continues to delete and the error is returned once the complete removal is done.
// `a` is only used on Windows...
pub fn rmdir_all(path string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	items := ls(path, alloc)!
	failed := ''
	for item in items {
		full :: join_path_single(path, item, alloc)
		if is_dir(full, alloc) && !is_link(full, alloc) {
			rmdir_all(full, alloc) or {
				if failed == '' {
					failed = err.msg()
				}
			}
		} else {
			rm(full, alloc) or {
				if failed == '' {
					failed = err.msg()
				}
			}
		}
		alloc.free(full.str)
		alloc.free(item.str)
	}
	items.free()
	if failed != '' {
		return error(failed)
	}
	rmdir(path, alloc)!
}

// __create_folder_when_it_does_not_exist creates `path` (and its parents) if it is not already there.
fn __create_folder_when_it_does_not_exist(path string, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	if is_dir(path, alloc) || is_link(path, alloc) {
		return
	}
	i := 0
	for i < 10 {
		mkdir_all(path, mode: 0o700, allocator: alloc) or {
			if is_dir(path, alloc) || is_link(path, alloc) {
				// folder now exists - maybe created by another process? Use it
				return
			}
			time.sleep(time.millisecond) // wait a bit before retrying
			i = i + 1
			continue
		}
		break
	}
	if is_dir(path, alloc) || is_link(path, alloc) {
		return
	}
	panic('failed to create folder "${path}"')
}

// __normalize_path rewrites the `plen` bytes at `p` in place.
// __normalize_path returns the length of the normalized path.
// NOTE: separators are unified to the platform separator, and `//` and `/./` are collapsed
fn __normalize_path(p &u8, plen int) int {
	rs :: c_path_separator.at(0) // used platform separator
	fs :: if rs == c_slash { c_backslash } else { c_slash } // "wrong" separator to replace
	i := 0
	for i < plen {
		if p[i] == fs {
			p[i] = rs
		}
		i = i + 1
	}
	w := 0
	r := 0
	for r < plen {
		c :: p[r]
		if c == rs {
			// drop dots between two separators: `/./` becomes `/`
			if r + 2 < plen && p[r + 1] == c_dot && p[r + 2] == rs {
				r = r + 2
				continue
			}
			// collapse repeated separators into a single one
			if w > 0 && p[w - 1] == rs {
				r = r + 1
				continue
			}
		}
		p[w] = c
		w = w + 1
		r = r + 1
	}
	return w
}

// dir returns all but the last element of path, typically the path's directory.
// After dropping the final element, trailing slashes are removed.
// If the path is empty, dir returns ".". If the path consists entirely of separators,
// dir returns a single separator.
// The returned path does not end in a separator unless it is the root directory, it is always allocated via `a`.
pub fn dir(path string, a mem.Allocator) string {
	if path == '' {
		return '.'.clone(a)
	}
	detected_path_separator :: if path.contains('/') { '/' } else { '\\' }
	pos :: path.last_index(detected_path_separator) or { return '.'.clone(a) }
	if pos == 0 {
		return detected_path_separator.clone(a)
	}
	return path.substr(0, pos, a)
}

// base returns the last element of path.
// Trailing path separators are removed before extracting the last element.
// If the path is empty, base returns ".". If the path consists entirely of separators, base returns a
// single separator.
pub fn base(path string, a mem.Allocator) string {
	if path == '' {
		return '.'.clone(a)
	}
	detected_path_separator :: if path.contains('/') { '/' } else { '\\' }
	if path == detected_path_separator {
		return detected_path_separator.clone(a)
	}
	if path.ends_with(detected_path_separator) {
		path2 :: path.substr(0, int(path.len) - 1, a)
		pos :: path2.last_index(detected_path_separator) or { return path2 }
		res :: path2.substr(pos + 1, int(path2.len), a)
		alloc :: __pick_allocator(a, context.@allocator)
		alloc.free(path2.str)
		return res
	}
	pos :: path.last_index(detected_path_separator) or { return path.clone(a) }
	return path.substr(pos + 1, int(path.len), a)
}

// file_name returns all characters found after the last occurrence of `path_separator`, file extension included.
pub fn file_name(path string, a mem.Allocator) string {
	detected_path_separator :: if path.contains('/') { '/' } else { '\\' }
	return path.all_after_last(detected_path_separator, a)
}

// join_path joins `base` and any number of `dirs` into a single path separated by the platform directory separator.
// * separators on `base` are trimmed
// * empty segments are ignored
// * the returned string is normalized
// * empty `base` returns a relative path
pub fn join_path(base string, dirs ...string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	sep :: c_path_separator.at(0)

	// trim trailing separators off `base`
	blen := int(base.len)
	for blen > 0 && __is_separator(base.str[blen - 1]) {
		blen = blen - 1
	}
	total := blen
	for d in dirs {
		if d.len > 0 {
			total = total + 1 + int(d.len)
		}
	}
	buf :: alloc.alloc(u64(total + 1))
	p := &u8(buf)
	n := 0
	i := 0
	for i < blen {
		p[n] = base.str[i]
		n = n + 1
		i = i + 1
	}
	for d in dirs {
		dlen :: int(d.len)
		if dlen > 0 {
			p[n] = sep
			n = n + 1
			i = 0
			for i < dlen {
				p[n] = d.str[i]
				n = n + 1
				i = i + 1
			}
		}
	}
	p[n] = 0
	n = __normalize_path(p, n)

	// nothing to be relative to :) use absolute path
	if base.len == 0 {
		n = __trim_leading_separators(p, n)
	}
	p[n] = 0
	return string{
		str: p
		len: u32(n)
	}
}

// __trim_leading_separators drops the separators `p` starts with, returning the new length.
fn __trim_leading_separators(p &u8, n int) int {
	s := 0
	for s < n && __is_separator(p[s]) {
		s = s + 1
	}
	if s == 0 {
		return n
	}
	j := 0
	for j < n - s {
		p[j] = p[j + s]
		j = j + 1
	}
	return n - s
}

// join_path_single appends `elem` after `base`, separated by the platform separator.
// * trailing separators on `base` are trimmed
// * empty `elem` is ignored
// * the returned string is normalized
// * empty `base` returns a relative path
pub fn join_path_single(base string, elem string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	sep :: c_path_separator.at(0)

	// trim trailing separators off `base`
	blen := int(base.len)
	for blen > 0 && __is_separator(base.str[blen - 1]) {
		blen = blen - 1
	}
	elen :: int(elem.len)
	buf :: alloc.alloc(u64(blen + elen + 2))
	p := &u8(buf)
	n := 0
	i := 0
	for i < blen {
		p[n] = base.str[i]
		n = n + 1
		i = i + 1
	}
	if elen > 0 {
		p[n] = sep
		n = n + 1
		i = 0
		for i < elen {
			p[n] = elem.str[i]
			n = n + 1
			i = i + 1
		}
	}
	p[n] = 0
	n = __normalize_path(p, n)

	// nothing to be relative to :) use absolute path
	if base.len == 0 {
		n = __trim_leading_separators(p, n)
	}
	p[n] = 0
	return string{
		str: p
		len: u32(n)
	}
}

// __get_long_path returns the long form of `path`.
// NOTE: Windows only
// A short 8.3 name (containing `~`) is expanded via `GetLongPathNameW`. Input is returned on failure.
fn __get_long_path(path string, a mem.Allocator) string {
	$if @os.windows {
		if !path.contains_u8(c_tilde) {
			return path
		}
		alloc :: __pick_allocator(a, context.@allocator)
		short :: path.to_wide(allocator: alloc)
		buf_wchars :: 4096
		longbuf :: alloc.alloc(u64(buf_wchars * 2))
		res :: GetLongPathNameW(short, &u16(longbuf), u32(buf_wchars))
		if res == 0 {
			return path
		}
		return string_from_wide(&u16(longbuf), alloc)
	} $else {
		return path
	}
}

// temp_dir returns the path to a folder suitable for storing temporary files.
pub fn temp_dir(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.macos {
		// avoid /var/folders/6j/cmsk8gd90pd.... on macs
		return '/tmp'.clone(alloc)
	} $else $if @os.windows {
		path := getenv('TMPDIR', alloc) or { ''.clone(alloc) }
		if path == '' {
			path = getenv('TEMP', alloc) or { ''.clone(alloc) }
		}
		if path == '' {
			path = getenv('TMP', alloc) or { ''.clone(alloc) }
		}
		if path == '' {
			path = 'C:/tmp'
		}
		return __get_long_path(path, alloc)
	} $else $if @os.android {
		path := getenv('TMPDIR', alloc) or { ''.clone(alloc) }
		if path == '' {
			alloc.free(path.str)
			path = if is_dir('/data/local/tmp', alloc) { '/data/local/tmp'.clone(alloc) } else { cache_dir(alloc) }
		}
		return path
	} $else {
		path := getenv('TMPDIR', alloc) or { ''.clone(alloc) }
		if path == '' {
			alloc.free(path.str)
			path = '/tmp'.clone(alloc)
		}
		return path
	}
}

// w_tmp_dir returns a folder that is writable to W programs, *and* specific to the OS user.
// It can be overridden by setting the env variable `W_TMP`, and is created if it does not exist.
// (W's equivalent of V's `vtmp_dir`.)
pub fn w_tmp_dir(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	wtmp := getenv('W_TMP', alloc) or { ''.clone(alloc) }
	if wtmp.len > 0 {
		__create_folder_when_it_does_not_exist(wtmp, alloc)
		return wtmp
	}
	alloc.free(wtmp.str)
	uid :: getuid()
	root := temp_dir(alloc)
	uid_dir := 'w_${uid}'@(alloc)
	tmp :: join_path_single(root, uid_dir, alloc)
	alloc.free(uid_dir.str)
	alloc.free(root.str)
	__create_folder_when_it_does_not_exist(tmp, alloc)
	setenv('W_TMP', tmp, true)
	return tmp
}

// home_dir returns the path to the current user's home directory.
pub fn home_dir(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		return getenv('USERPROFILE', alloc) or { ''.clone(alloc) }
	} $else {
		return getenv('HOME', alloc) or { ''.clone(alloc) }
	}
}

fn xdg_home_folder(ename string, lpath string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	xdg_folder :: getenv(ename, alloc) or { ''.clone(alloc) }
	folder :: if xdg_folder != '' { xdg_folder } else { join_path_single(home_dir(alloc), lpath, alloc) }
	__create_folder_when_it_does_not_exist(folder, alloc)
	return folder
}

app_data_dir := '' // private data dir of an Android app, see `set_app_data_dir`

// set_app_data_dir sets the private data dir of an Android app, which `config_dir` returns.
// The `android` app glue sets it to the internal data path of the activity before `main` runs.
pub fn set_app_data_dir(path string) {
	alloc :: mem.default_allocator()
	if app_data_dir.len > 0 {
		alloc.free(app_data_dir.str)
	}
	app_data_dir = if path.len > 0 { path.clone(alloc) } else { '' }
}

// config_dir returns the path to the user configuration directory, or an error if it can not be found.
// It is `%AppData%` on Windows, `$HOME/Library/Application Support` on macOS, the private data dir of Android apps
// and `$XDG_CONFIG_HOME` or `$HOME/.config` on other platforms.
// NOTE: The directory is not created if it does not exist
pub fn config_dir(a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		app_data :: getenv('AppData', alloc) or { ''.clone(alloc) }
		if app_data.len > 0 {
			return app_data
		}
	} $else $if @os.macos || @os.ios {
		home :: home_dir(alloc)
		if home.len > 0 {
			return join_path_single(home, 'Library/Application Support', alloc)
		}
	} $else {
		$if @os.android {
			if app_data_dir.len > 0 {
				return app_data_dir.clone(alloc)
			}
		}
		xdg_config :: getenv('XDG_CONFIG_HOME', alloc) or { ''.clone(alloc) }
		if xdg_config.len > 0 {
			return xdg_config
		}
		home :: home_dir(alloc)
		if home.len > 0 {
			return join_path_single(home, '.config', alloc)
		}
	}
	return error('os: can not find the config directory')
}

// cache_dir returns the path to a *writable* user-specific folder, suitable for writing non-essential data.
// See: https://specifications.freedesktop.org/basedir-spec/latest/ .
// There is a single base directory relative to which user-specific non-essential
// (cached) data should be written. This directory is defined by the environment
// variable `$XDG_CACHE_HOME`.
// `$XDG_CACHE_HOME` defines the base directory relative to which user specific
// non-essential data files should be stored. If `$XDG_CACHE_HOME` is either not set
// or empty, a default equal to `$HOME/.cache` should be used.
// NOTE: This function ensures that the returned directory exists and panics if directory creation fails.
pub fn cache_dir(a mem.Allocator) string {
	return xdg_home_folder('XDG_CACHE_HOME', '.cache', a)
}

// data_dir returns the path to a *writable* user-specific folder, suitable for writing application data.
// See: https://specifications.freedesktop.org/basedir-spec/latest/ .
// There is a single base directory relative to which user-specific data files should be written.
// This directory is defined by the environment variable `$XDG_DATA_HOME`.
// If `$XDG_DATA_HOME` is either not set or empty, a default equal to
// `$HOME/.local/share` should be used.
// NOTE: This function ensures that the returned directory exists and panics if directory creation fails.
pub fn data_dir(a mem.Allocator) string {
	return xdg_home_folder('XDG_DATA_HOME', '.local/share', a)
}

// state_dir returns a *writable* folder user-specific folder.
// It is suitable for storing state data, that should persist between (application) restarts,
// but that is not important or portable enough to the user that it should be stored in os.data_dir().
// See: https://specifications.freedesktop.org/basedir-spec/latest/ .
// `$XDG_STATE_HOME` defines the base directory relative to which user-specific state files should be stored.
// If `$XDG_STATE_HOME` is either not set or empty, a default equal to
// `$HOME/.local/state should be used`.
// It may contain:
// * actions history (logs, history, recently used files, ...)
// * current state of the application that can be reused on a restart (view, layout, open files, undo history, ...)
// NOTE: This function ensures that the returned directory exists and panics if directory creation fails.
pub fn state_dir(a mem.Allocator) string {
	return xdg_home_folder('XDG_STATE_HOME', '.local/state', a)
}

// local_bin_dir returns `$HOME/.local/bin`, which is *guaranteed* to be in the PATH of the current user.
// It is compatible with distributions, following the XDG spec from https://specifications.freedesktop.org/basedir-spec/latest/ :
// > User-specific executable files may be stored in `$HOME/.local/bin`.
// > Distributions should ensure this directory shows up in the UNIX $PATH environment variable, at an appropriate place.
// NOTE: This function ensures that the returned directory exists and panics if directory creation fails.
pub fn local_bin_dir(a mem.Allocator) string {
	return xdg_home_folder('LOCAL_BIN_DIR', '.local/bin', a) // provides a way to test by setting an env variable
}

// is_executable returns `true` if `path` is executable.
pub fn is_executable(path string, a mem.Allocator) bool {
	$if @os.windows {
		// NOTE: Windows has no execute permission bit, an existing path with an executable suffix is executable
		return exists(path, a) && (path.ends_with('.exe') || path.ends_with('.bat') || path.ends_with('.cmd'))
	} $else {
		return c_access(&char(path.str), c_x_ok) != -1
	}
}

c_executable_suffixes :: $if @os.windows { [4]string{'.exe', '.bat', '.cmd', ''} } $else { [1]string{''} }

// find_abs_path_of_executable searches the environment PATH for the absolute path of the given
// executable name, the returned path is allocated via `a`.
pub fn find_abs_path_of_executable(exe_name string, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	if exe_name == '' {
		return error('expected non empty `exe_name`')
	}
	if is_abs_path(exe_name) {
		return real_path(exe_name, alloc)
	}
	path :: getenv('PATH', alloc) or { ''.clone(alloc) }
	delim :: $if @os.windows { ';' } $else { ':' }
	paths := path.split(delim, alloc)
	res := ''
	for suffix in c_executable_suffixes {
		exe := '${exe_name}${suffix}'@(alloc)
		for p in paths {
			found_abs_path :: join_path_single(p, exe, alloc)
			if exists(found_abs_path, alloc) && is_executable(found_abs_path, alloc) {
				res = found_abs_path
				break
			}
			alloc.free(found_abs_path.str)
		}
		alloc.free(exe.str)
		if res != '' {
			break
		}
	}
	for p in paths {
		alloc.free(p.str)
	}
	paths.free()
	if path != '' {
		alloc.free(path.str)
	}
	if res != '' {
		abs :: real_path(res, alloc)
		alloc.free(res.str)
		return abs
	}
	return error('failed to find executable'@error)
}

// executable returns the path name of the executable that started the current process (allocated via `a`).
pub fn executable(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	// NOTE: `+ 1` keeps a byte for the NUL `readlink` does not write
	result :: alloc.alloc(u64(c_max_path_buffer_size + 1))
	$if @os.windows {
		pu16_result :: &u16(result)
		len :: GetModuleFileNameW(nil, pu16_result, u32(512))
		// determine if the file is a windows symlink
		attrs :: GetFileAttributesW(pu16_result)
		is_set :: attrs & u32(0x400) // FILE_ATTRIBUTE_REPARSE_POINT
		if is_set != 0 {
			// gets handle with GENERIC_READ, FILE_SHARE_READ, 0, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0
			file :: CreateFileW(pu16_result, u32(0x80000000), u32(1), nil, u32(3), u32(0x80), nil)
			if usize(file) != usize(i64(-1)) {
				final_path :: alloc.alloc(u64(c_max_path_buffer_size))
				// https://docs.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-getfinalpathnamebyhandlew
				final_len :: GetFinalPathNameByHandleW(file, &u16(final_path), u32(c_max_path_buffer_size), u32(0))
				CloseHandle(file)
				if final_len < u32(c_max_path_buffer_size) && final_len != 0 {
					sret :: string_from_wide2(&u16(final_path), int(final_len), alloc)
					// remove `\\?\` from beginning (see link above)
					res :: sret.substr(4, int(sret.len), alloc)
					alloc.free(sret.str)
					alloc.free(final_path)
					alloc.free(result)
					return res
				} else if final_len != 0 {
					eprintln('os.executable() saw that the executable file path was too long')
				}
				alloc.free(final_path)
			}
		}
		res :: string_from_wide2(pu16_result, int(len), alloc)
		alloc.free(result)
		return res
	}
	$if @os.macos {
		pid :: c_getpid()
		ret :: proc_pidpath(pid, result, u32(c_max_path_len))
		if ret <= 0 {
			eprintln('os.executable() failed at calling proc_pidpath with pid: ${pid} . proc_pidpath returned ${ret} '@temp)
			alloc.free(result)
			return executable_fallback(alloc)
		}
		res :: cstring_to_wstring(&u8(result), alloc)
		alloc.free(result)
		return res
	}
	$if @os.freebsd {
		bufsize :: &usize(alloc.alloc(u64(8)))
		bufsize[0] = usize(c_max_path_buffer_size)
		mib :: &int(alloc.alloc(u64(16)))
		mib[0] = 1 // CTL_KERN
		mib[1] = 14 // KERN_PROC
		mib[2] = 12 // KERN_PROC_PATHNAME
		mib[3] = -1
		sysctl(mib, u32(4), result, bufsize, nil, usize(0))
		alloc.free(mib)
		alloc.free(bufsize)
		res :: cstring_to_wstring(&u8(result), alloc)
		alloc.free(result)
		return res
	}
	$if @os.openbsd {
		// Sadly, unlike on FreeBSD, there is still no reliable way, to get the full path of the
		// current process in OpenBSD. However, we can try our best, by first checking, if the passed
		// argv[0] to the process, contains an absolute path (starting with /), according to the kernel,
		// and only go use the slower PATH scanning fallback method, when it does not.
		// See also https://github.com/gpakosz/whereami/blob/master/src/whereami.c#L591
		// and https://github.com/ziglang/zig/issues/6718#issuecomment-711134120 .
		pbuf := &&u8(result)
		bufsize :: &usize(alloc.alloc(u64(8)))
		bufsize[0] = usize(c_max_path_buffer_size)
		mib :: &int(alloc.alloc(u64(16)))
		mib[0] = 1 // CTL_KERN
		mib[1] = 55 // KERN_PROC_ARGS
		mib[2] = c_getpid()
		mib[3] = 1 // KERN_PROC_ARGV
		res := ''
		if sysctl(mib, u32(4), nil, bufsize, nil, usize(0)) == 0 {
			big :: bufsize[0] > usize(c_max_path_buffer_size)
			if big {
				pbuf = &&u8(alloc.alloc(u64(bufsize[0])))
			}
			if sysctl(mib, u32(4), pbuf, bufsize, nil, usize(0)) == 0 {
				argv0 :: pbuf[0]
				if argv0[0] == c_slash {
					res = cstring_to_wstring(argv0, alloc)
				}
			}
			if big {
				alloc.free(pbuf)
			}
		}
		alloc.free(mib)
		alloc.free(bufsize)
		alloc.free(result)
		if res != '' {
			return res
		}
		return executable_fallback(alloc)
	}

	// NOTE: W has no `@os.netbsd` / `@os.dragonfly` (`/proc/curproc/exe`, `/proc/curproc/file`)
	$if @os.linux || @os.android {
		count :: c_readlink(c'/proc/self/exe', &char(result), usize(c_max_path_len))
		if count < 0 {
			eprintln('os.executable() failed at reading /proc/self/exe to get exe path')
			alloc.free(result)
			return executable_fallback(alloc)
		}
		p := &u8(result)
		p[count] = 0
		res :: cstring_to_wstring(p, alloc)
		alloc.free(result)
		return res
	}
	alloc.free(result)
	return executable_fallback(alloc)
}

// executable_fallback is used if there is not a more platform specific and accurate implementation.
// It relies on path manipulation of `arguments()[0]` and `wd_at_startup`, so it may not work properly in
// all cases, but it should be better, than just using `arguments()[0]` directly.
fn executable_fallback(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	args := arguments(alloc)
	if args.len == 0 {
		// we are early in the bootstrap, the arguments have not been initialized yet :-|
		args.free()
		return ''
	}
	exepath := args[0].clone(alloc)
	for arg in args {
		alloc.free(arg.str)
	}
	args.free()
	$if @os.windows {
		if !exepath.contains('.exe') {
			old :: exepath
			exepath = '${old}.exe'@(alloc)
			alloc.free(old.str)
		}
	}
	if !is_abs_path(exepath) {
		other_separator :: $if @os.windows { '/' } $else { '\\' }
		rexepath :: exepath.replace(other_separator, c_path_separator, alloc)
		if rexepath.contains(c_path_separator) {
			joined :: join_path_single(wd_at_startup, exepath, alloc)
			alloc.free(exepath.str)
			exepath = joined
		} else {
			// no choice but to try to walk the PATH folders :-| ...
			foundpath :: find_abs_path_of_executable(exepath, alloc) or { '' }
			if foundpath != '' {
				alloc.free(exepath.str)
				exepath = foundpath
			}
		}
		alloc.free(rexepath.str)
	}
	res :: real_path(exepath, alloc)
	alloc.free(exepath.str)
	return res
}

// mv moves the file or directory at `src` to `dst`.
pub fn mv(src string, dst string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		ws :: src.to_wide(allocator: alloc)
		wd :: dst.to_wide(allocator: alloc)
		rc :: _wrename(ws, wd)
		alloc.free(ws)
		alloc.free(wd)
		if rc != 0 {
			return error('mv failed for "${src}" -> "${dst}"'@error)
		}
	} $else {
		if c_rename(&char(src.str), &char(dst.str)) != 0 {
			return error(posix_get_error_msg(errno_ptr()[0], alloc))
		}
	}
}

// cp_all will recursively copy `src` to `dst`, optionally overwriting files or dirs in `dst`.
pub fn cp_all(src string, dst string, overwrite bool, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	source_path :: real_path(src, alloc)
	dest_path :: real_path(dst, alloc)
	defer {
		alloc.free(source_path.str)
		alloc.free(dest_path.str)
	}
	if !exists(source_path, alloc) {
		return error("Source path doesn't exist")
	}
	// single file copy
	if !is_dir(source_path, alloc) {
		fname :: file_name(source_path, alloc)
		adjusted_path :: if is_dir(dest_path, alloc) {
			join_path_single(dest_path, fname, alloc)
		} else {
			dest_path.clone(alloc)
		}
		defer {
			alloc.free(fname.str)
			alloc.free(adjusted_path.str)
		}
		if exists(adjusted_path, alloc) {
			if overwrite {
				rm(adjusted_path, alloc)!
			} else {
				return error('Destination file path already exist')
			}
		}
		cp(source_path, adjusted_path, allocator: alloc)!
		return
	}
	if !exists(dest_path, alloc) {
		mkdir(dest_path, allocator: alloc)!
	}
	if !is_dir(dest_path, alloc) {
		return error('Destination path is not a valid directory')
	}
	files := ls(source_path, alloc)!
	defer {
		for file in files {
			alloc.free(file.str)
		}
		files.free()
	}
	for file in files {
		sp :: join_path_single(source_path, file, alloc)
		dp :: join_path_single(dest_path, file, alloc)
		defer {
			alloc.free(sp.str)
			alloc.free(dp.str)
		}
		if is_dir(sp, alloc) {
			if !exists(dp, alloc) {
				mkdir(dp, allocator: alloc)!
			}
		}
		cp_all(sp, dp, overwrite, alloc) or {
			rmdir(dp, alloc) or { return err }
			return err
		}
	}
}

@[params]
pub struct MvParams {
	overwrite bool = true
	allocator mem.Allocator
}

// mv_by_cp copies files or folders from `source` to `target`. If copy is successful, `source` is deleted.
// mv_by_cp is useful when the paths are not on the same drive/mount/partition/filesystem.
pub fn mv_by_cp(source string, target string, opts MvParams) ! {
	cp_all(source, target, opts.overwrite, opts.allocator)!
	if is_dir(source, opts.allocator) {
		rmdir_all(source, opts.allocator)!
		return
	}
	rm(source, opts.allocator)!
}

// TODO: needs a C header parser:
// C `<fcntl.h>` `O_RDONLY`, `O_WRONLY`, `O_CREAT`, `O_TRUNC`, `O_EXCL` and `<sys/stat.h>` `S_IRUSR`, `S_IWUSR`
$if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	c_o_rdonly :: 0x0000
	c_o_wronly :: 0x0001
	c_o_creat :: 0x0200
	c_o_trunc :: 0x0400
	c_o_excl :: 0x0800
} $else {
	c_o_rdonly :: 0
	c_o_wronly :: 1
	c_o_creat :: 0o100
	c_o_trunc :: 0o1000
	c_o_excl :: 0o200
}
c_s_irusr :: u32(0o400)
c_s_iwusr :: u32(0o200)

// quoted_path quotes `path` for use in a shell command, allocated via `a`.
pub fn quoted_path(path string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		return if path.ends_with(c_path_separator) {
			'"${path}${c_path_separator}"'@(alloc)
		} else {
			'"${path}"'@(alloc)
		}
	} $else {
		return "'${path}'"@(alloc)
	}
}

@[params]
pub struct CopyParams {
	fail_if_exists bool
	allocator      mem.Allocator
}

// cp copies the file src to the file or directory dst. If dst specifies a directory, the file will be copied into dst
// using the base filename from src. If dst specifies a file that already exists, it will be replaced by
// default. Can be overridden to fail by setting fail_if_exists: true
pub fn cp(src string, dst string, config CopyParams) ! {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	$if @os.windows {
		w_src := src.replace('/', '\\', alloc)
		w_dst := dst.replace('/', '\\', alloc)
		if is_dir(w_dst, alloc) {
			name := file_name(w_src, alloc)
			w_dst = join_path_single(w_dst, name, alloc)
		}
		if CopyFileW(w_src.to_wide(allocator: alloc), w_dst.to_wide(allocator: alloc), config.fail_if_exists) == 0 {
			return error('cp: failed to copy ${src} to ${dst}'@error)
		}
	} $else {
		w_dst := dst
		if is_dir(dst, alloc) {
			name := file_name(src, alloc)
			w_dst = join_path_single(w_dst, name, alloc)
			alloc.free(name.str)
		}
		fp_from := c_open(&char(src.str), c_o_rdonly, u32(0))
		if fp_from < 0 { // Check if file opened
			return error('cp: failed to open ${src} for reading'@error, code: fp_from)
		}
		mode_flags := c_s_iwusr | c_s_irusr
		open_flags := c_o_wronly | c_o_creat | c_o_trunc
		if config.fail_if_exists {
			open_flags = open_flags | c_o_excl
		}
		fp_to := c_open(&char(w_dst.str), open_flags, mode_flags)
		if fp_to < 0 { // Check if file opened (permissions problems ...)
			c_close(fp_from)
			return error('cp: failed to open ${w_dst} for writing'@error, code: fp_to)
		}
		buf := [1024]u8{}
		count := 0
		for {
			count = int(c_read(fp_from, &buf[0], usize(1024)))
			if count == 0 {
				break
			}
			if c_write(fp_to, &buf[0], usize(count)) < 0 {
				c_close(fp_to)
				c_close(fp_from)
				return error('cp: failed to write to ${w_dst}'@error, code: -1)
			}
		}
		from_mode := __stat_mode(src, true, alloc) or {
			c_close(fp_to)
			c_close(fp_from)
			return error('failed to stat ${src}'@error, code: -1)
		}
		if c_chmod(&char(w_dst.str), u32(from_mode)) < 0 {
			c_close(fp_to)
			c_close(fp_from)
			return error('failed to set permissions for ${w_dst}'@error, code: -1)
		}
		c_close(fp_to)
		c_close(fp_from)
	}
}

@[params]
pub struct WalkParams {
	hidden    bool
	allocator mem.Allocator
}

// walk_ext returns a recursive list of all files in `path` ending with `ext`.
// For listing only one level deep, see: `os.ls`
pub fn walk_ext(path string, ext string, opts WalkParams) []string {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	res := []string{@allocator: alloc}
	impl_walk_ext(path, ext, &res, opts, alloc)
	return res
}

fn impl_walk_ext(path string, ext string, out &[]string, opts WalkParams, alloc mem.Allocator) {
	if !is_dir(path, alloc) {
		return
	}
	files := ls(path, alloc) or { return }
	defer {
		for file in files {
			alloc.free(file.str)
		}
		files.free()
	}
	separator :: if path.ends_with(c_path_separator) { '' } else { c_path_separator }
	for file in files {
		if !opts.hidden && file.starts_with('.') {
			continue
		}
		p := '${path}${separator}${file}'@(alloc)
		if is_dir(p, alloc) && !is_link(p, alloc) {
			impl_walk_ext(p, ext, out, opts, alloc)
			alloc.free(p.str)
		} else if file.len > ext.len && file.ends_with(ext) {
			out << p
		} else {
			alloc.free(p.str)
		}
	}
}

pub alias WalkFn = fn (path string, user_data &void)

// walk calls `walk_fn` with `user_data` for all files (including sub directories) in `path`.
// NOTE: Links to directories is not followed
pub fn walk(path string, walk_fn WalkFn, user_data &void, opts WalkParams) {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	if !is_dir(path, alloc) {
		return
	}
	files := ls(path, alloc) or { return }
	separator :: if path.ends_with(c_path_separator) { '' } else { c_path_separator }
	for file in files {
		if !opts.hidden && file.starts_with('.') {
			continue
		}
		file_path :: '${path}${separator}${file}'@(alloc)
		if is_dir(file_path, alloc) && !is_link(file_path, alloc) {
			walk(file_path, walk_fn, user_data, opts)
		} else {
			walk_fn(file_path, user_data)
		}
		alloc.free(file_path.str)
	}
	for file in files {
		alloc.free(file.str)
	}
	files.free()
}

// chmod sets the permission bits of the file at `path` to `mode`, like `0o755`.
pub fn chmod(path string, mode u32) ! {
	if c_chmod(&char(path.str), mode) < 0 {
		return error('chmod: failed to set the mode of ${path} to ${mode}: ${posix_get_error_msg(*errno_ptr(), context.error_allocator)}'@error, code: *errno_ptr())
	}
	return
}

// readlink returns the target of symbolic link `path` (allocated via `a`).
pub fn readlink(path string, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		return error('readlink: not supported on Windows, ${path}'@error)
	} $else {
		buf := &u8(alloc.alloc(u64(c_max_path_buffer_size + 1)))
		count :: c_readlink(&char(path.str), &char(buf), usize(c_max_path_buffer_size))
		if count < 0 {
			alloc.free(buf)
			return error('readlink: failed to read link ${path}: ${posix_get_error_msg(*errno_ptr(), context.error_allocator)}'@error, code: *errno_ptr())
		}
		buf[count] = 0
		return string{
			str: buf
			len: u32(count)
		}
	}
}
