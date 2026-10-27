// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// Unix (libc)
fn c_fopen(path &char, mode &char) &void $foreign libc 'fopen'

fn c_fclose(fp &void) int $foreign libc 'fclose'

fn c_fread(ptr &void, size usize, nmemb usize, stream &void) usize $foreign libc 'fread'

fn c_fwrite(ptr &void, size usize, nmemb usize, stream &void) usize $foreign libc 'fwrite'

// POSIX 64 bit. `off_t` is 64 bit on the 64 bit targets W supports.
// `fseek`/`ftell` use 32 bit `long` on Windows which is *urgh* for files ~2 GiB...
fn c_fseeko(stream &void, offset i64, whence int) int $foreign libc 'fseeko'

fn c_ftello(stream &void) i64 $foreign libc 'ftello'

// The VM's `fseeko`/`ftello` on 32-bit Linux, where `off_t` is 32 bit. The C backend gets the 64 bit ones
// from `_FILE_OFFSET_BITS` (`os.w`) and `<stdio.h>`.
fn c_fseeko64(stream &void, offset i64, whence int) int $foreign libc 'fseeko64'

fn c_ftello64(stream &void) i64 $foreign libc 'ftello64'

fn c_rewind(stream &void) $foreign libc 'rewind'

fn c_feof(stream &void) int $foreign libc 'feof'

fn c_ferror(stream &void) int $foreign libc 'ferror'

fn c_strerror(code int) &char $foreign libc 'strerror'

// Windows C runtime (msvcrt)
fn _wfopen(path &u16, mode &u16) &void $foreign crt

fn crt_fclose(fp &void) int $foreign crt 'fclose'

fn crt_fread(ptr &void, size usize, nmemb usize, stream &void) usize $foreign crt 'fread'

fn crt_fwrite(ptr &void, size usize, nmemb usize, stream &void) usize $foreign crt 'fwrite'

fn crt_fseeki64(stream &void, offset i64, whence int) int $foreign crt '_fseeki64'

fn crt_ftelli64(stream &void) i64 $foreign crt '_ftelli64'

fn crt_rewind(stream &void) $foreign crt 'rewind'

fn crt_feof(stream &void) int $foreign crt 'feof'

fn crt_ferror(stream &void) int $foreign crt 'ferror'

// errno access
fn __errno_location() &int $foreign libc

fn c_errno_error() &int $foreign libc '__error'

fn crt_errno() &int $foreign crt '_errno'

// errno_ptr returns a pointer to the calling thread's C `errno`
fn errno_ptr() &int {
	$if @os.linux || @os.android || @os.wasm32_emcc {
		return __errno_location()
	} $else $if @os.macos || @os.freebsd || @os.openbsd {
		return c_errno_error()
	} $else $if @os.windows {
		return crt_errno()
	}
	return nil
}

// TODO: needs a C header parser:
// C `<stdio.h>` `SEEK_SET`, `SEEK_CUR`, `SEEK_END`, and `EINTR`
pub c_seek_set :: 0
pub c_seek_cur :: 1
pub c_seek_end :: 2

// c_off_max is the largest offset `fseek` accepts, mirroring a signed 64 bit `off_t`.
pub c_off_max :: u64(0x7FFF_FFFF_FFFF_FFFF)

c_file_buf_size :: 4096
c_eintr :: 4

// posix_get_error_msg returns a copy of the libc `strerror(code)` message (allocated via `a`).
pub fn posix_get_error_msg(code int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	p :: c_strerror(code)
	if p == nil {
		return ''
	}
	return cstring_to_wstring(&u8(p), alloc)
}

$if @os.windows {
	fn FormatMessageW(flags u32, source &void, message_id u32, language_id u32, buffer &void, size u32, arguments &void) u32 $foreign kernel32

	fn LocalFree(mem &void) &void $foreign kernel32
}

// Ref - https://docs.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-formatmessage
c_format_message_allocate_buffer :: 0x00000100
c_format_message_argument_array :: 0x00002000
c_format_message_from_hmodule :: 0x00000800
c_format_message_from_string :: 0x00000400
c_format_message_from_system :: 0x00001000
c_format_message_ignore_inserts :: 0x00000200

// Ref - winnt.h
c_sublang_neutral :: 0x00
c_sublang_default :: 0x01
c_lang_neutral :: c_sublang_neutral

// Ref - https://docs.microsoft.com/en-us/windows/win32/debug/system-error-codes--12000-15999-
c_max_error_code :: 15841

// ptr_win_get_error_msg return string (voidptr)
// representation of error, only for windows.
fn ptr_win_get_error_msg(code u32) &void {
	buf := &void(nil)
	// Check for code overflow
	if code > u32(c_max_error_code) {
		return buf
	}
	$if @os.windows {
		FormatMessageW(u32(c_format_message_allocate_buffer | c_format_message_from_system | c_format_message_ignore_inserts), nil, code, 0, &buf, 0, nil)
	}
	return buf
}

// get_error_msg return error code representation in string (allocated via `a`).
pub fn get_error_msg(code int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		if code < 0 { // skip negative
			return ''
		}
		ptr_text := ptr_win_get_error_msg(u32(code))
		if ptr_text == nil { // compare with null
			return ''
		}
		msg := string_from_wide(&u16(ptr_text), alloc)
		LocalFree(ptr_text)
		return msg
	} $else {
		return posix_get_error_msg(code, alloc)
	}
}

// vfopen returns an opened C file (`FILE *`) for `path` in `mode`, or an error on failure.
pub fn vfopen(path string, mode string, a mem.Allocator) !&void {
	if path == '' {
		return error('vfopen called with ""')
	}
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		wfp :: _wfopen(path.to_wide(allocator: alloc), mode.to_wide(allocator: alloc))
		if wfp == nil {
			return error('failed to open file "${path}"'@error)
		}
		return wfp
	} $else {
		fp :: c_fopen(&char(path.str), &char(mode.str))
		if fp == nil {
			return error('failed to open file "${path}"'@error)
		}
		return fp
	}
}

// fclose closes `fp` and returns `0` on success.
pub fn fclose(fp &void) int {
	$if @os.windows {
		return crt_fclose(fp)
	} $else {
		return c_fclose(fp)
	}
}

// fread reads `nmemb` items of `size` bytes from `stream` into `ptr`.
// fread returns the actual amount of items read.
pub fn fread(ptr &void, size usize, nmemb usize, stream &void) usize {
	$if @os.windows {
		return crt_fread(ptr, size, nmemb, stream)
	} $else {
		return c_fread(ptr, size, nmemb, stream)
	}
}

// fwrite writes `nmemb` items of `size` bytes from `ptr` to `stream`.
// fwrite returns the actual amount of items written.
pub fn fwrite(ptr &void, size usize, nmemb usize, stream &void) usize {
	$if @os.windows {
		return crt_fwrite(ptr, size, nmemb, stream)
	} $else {
		return c_fwrite(ptr, size, nmemb, stream)
	}
}

// fseek seeks `stream` to `offset` relative to `from` (`c_seek_set`, `c_seek_cur` or `c_seek_end`) and returns `0` on success.
pub fn fseek(stream &void, offset i64, from int) int {
	$if @os.windows {
		return crt_fseeki64(stream, offset, from)
	} $else $if @os.linux && (@arch.arm32 || @arch.i386) && !@backend.c {
		return c_fseeko64(stream, offset, from)
	} $else {
		return c_fseeko(stream, offset, from)
	}
}

// ftell returns the current position of `stream`, or a negative value on error.
pub fn ftell(stream &void) i64 {
	$if @os.windows {
		return crt_ftelli64(stream)
	} $else $if @os.linux && (@arch.arm32 || @arch.i386) && !@backend.c {
		return c_ftello64(stream)
	} $else {
		return c_ftello(stream)
	}
}

// rewind sets the position of `stream` back to the start.
pub fn rewind(stream &void) {
	$if @os.windows {
		crt_rewind(stream)
	} $else {
		c_rewind(stream)
	}
}

// feof returns a `!= 0` value when the end of (EOF) `stream` has been reached.
pub fn feof(stream &void) int {
	$if @os.windows {
		return crt_feof(stream)
	} $else {
		return c_feof(stream)
	}
}

// ferror returns a `!= 0` value if the error indicator of `stream` is set.
pub fn ferror(stream &void) int {
	$if @os.windows {
		return crt_ferror(stream)
	} $else {
		return c_ferror(stream)
	}
}

// find_cfile_size returns the byte size of the open file `fp` by seeking to its end.
// NOTE: Musl's `fseek` returns -1 for virtual files, while Glibc's returns 0.
fn find_cfile_size(fp &void) !int {
	cseek :: fseek(fp, i64(0), c_seek_end)
	raw_fsize :: ftell(fp)
	if raw_fsize != 0 && cseek != 0 {
		return error('fseek failed')
	}
	if cseek != 0 && raw_fsize < 0 {
		return error('ftell failed')
	}
	len :: int(raw_fsize)
	// For files > 2GB, `ftell` can return values that, cast to `int`, become negative.
	if i64(len) < raw_fsize {
		return error('int(${raw_fsize}) cast results in ${len}'@error)
	}
	rewind(fp)
	return len
}

// slurp_file reads all of `fp` in `c_file_buf_size` chunks *without* knowing file size.
// slurp_file can be used for zero sized files, virtual filesystem like `/proc/cpuinfo` etc.
fn slurp_file(fp &void, a mem.Allocator) []u8 {
	res := []u8{cap: c_file_buf_size, @allocator: a}
	buf :: a.alloc(u64(c_file_buf_size))
	pbuf :: &u8(buf)
	for {
		n :: int(fread(buf, usize(1), usize(c_file_buf_size), fp))
		if n <= 0 {
			break
		}
		i := 0
		for i < n {
			res << pbuf[i]
			i = i + 1
		}
	}
	a.free(buf)
	return res
}

// read_bytes returns all bytes read from the file in `path` (allocated via `a`).
pub fn read_bytes(path string, a mem.Allocator) ![]u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: vfopen(path, 'rb', alloc)!
	defer {
		fclose(fp)
	}
	fsize :: find_cfile_size(fp)!
	if fsize == 0 {
		return slurp_file(fp, alloc)
	}
	res := []u8{len: fsize, @allocator: alloc}
	nr_read :: int(fread(res.data, usize(1), usize(fsize), fp))
	if nr_read == 0 && fsize > 0 {
		return error('fread failed')
	}
	res.len = nr_read
	return res
}

// read_file reads the *complete* file in `path` and returns it as a `string` (allocated via `a`).
pub fn read_file(path string, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: vfopen(path, 'rb', alloc)!
	defer {
		fclose(fp)
	}
	allocate :: find_cfile_size(fp)!
	if allocate == 0 {
		b :: slurp_file(fp, alloc)
		return __bytes_to_string(b, alloc)
	}
	buf :: alloc.alloc(u64(allocate + 1))
	str := &u8(buf)
	nelements :: int(fread(buf, usize(1), usize(allocate), fp))
	is_eof :: feof(fp)
	is_error :: ferror(fp)
	if is_eof == 0 && is_error != 0 {
		alloc.free(buf)
		return error('fread failed')
	}
	str[nelements] = 0
	if nelements == 0 {
		// Likely a virtual file from `/sys` or `/proc` whose size was not reliably reported.
		// Fall back to the NUL-terminated length, like V's `vstring()`.
		n := 0
		for str[n] != u8(0) {
			n = n + 1
		}
		return string{
			str: str
			len: u32(n)
		}
	}
	return string{
		str: str
		len: u32(nelements)
	}
}

// write_full_buffer writes all of `buffer_len` bytes of `buffer` to `fp`, looping until done.
fn write_full_buffer(fp &void, buffer &void, buffer_len usize, a mem.Allocator) ! {
	if buffer_len <= usize(0) {
		return
	}
	alloc :: __pick_allocator(a, context.@allocator)
	perrno := errno_ptr()
	ptr := &u8(buffer)
	remaining := i64(buffer_len)
	for remaining > 0 {
		perrno[0] = 0
		x :: i64(fwrite(ptr, usize(1), usize(remaining), fp))
		cerror :: perrno[0]
		ptr = ptr + x
		remaining = remaining - x
		if cerror != 0 {
			if cerror == c_eintr {
				continue
			}
			if x != i64(buffer_len) {
				return error(posix_get_error_msg(cerror, alloc))
			}
		}
		if x <= 0 {
			return error('C.fwrite returned 0')
		}
	}
}

// TODO: add os.FileOptions or os.WriteOptions / os.ReadOptions ?

// write_file writes `text` to `path`.
// NOTE: write_file will overwrite `path` if it already exists.
pub fn write_file(path string, text string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: vfopen(path, 'wb', alloc)!
	defer {
		fclose(fp)
	}
	write_full_buffer(fp, text.str, usize(text.len), alloc)!
}

// write_bytes writes all the `bytes` to `path`.
// NOTE: write_bytes will overwrite `path` if it already exists.
pub fn write_bytes(path string, bytes []u8, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: vfopen(path, 'wb', alloc)!
	defer {
		fclose(fp)
	}
	write_full_buffer(fp, bytes.data, usize(bytes.len), alloc)!
}

// write_file_array writes the data in `buffer` to a file in `path`.
pub fn write_file_array(path string, buffer []$T, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: vfopen(path, 'wb', alloc)!
	defer {
		fclose(fp)
	}
	write_full_buffer(fp, buffer.data, usize(buffer.len * buffer.elem_size), alloc)!
}

// read_lines reads the file in `path` into an array of lines.
pub fn read_lines(path string, a mem.Allocator) ![]string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf :: read_file(path, alloc)!
	res :: buf.split_into_lines(alloc)
	alloc.free(buf.str)
	return res
}
