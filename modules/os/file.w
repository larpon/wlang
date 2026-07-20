// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// Unix (libc)
fn c_fopen(path &char, mode &char) &void $foreign libc 'fopen'

fn c_fclose(fp &void) int $foreign libc 'fclose'

fn c_fread(ptr &void, size usize, nmemb usize, stream &void) usize $foreign libc 'fread'

fn c_fwrite(ptr &void, size usize, nmemb usize, stream &void) usize $foreign libc 'fwrite'

fn c_fseek(stream &void, offset isize, whence int) int $foreign libc 'fseek'

fn c_ftell(stream &void) i64 $foreign libc 'ftell'

fn c_rewind(stream &void) $foreign libc 'rewind'

fn c_feof(stream &void) int $foreign libc 'feof'

fn c_ferror(stream &void) int $foreign libc 'ferror'

fn c_strerror(code int) &char $foreign libc 'strerror'

// Windows C runtime (msvcrt)
fn _wfopen(path &u16, mode &u16) &void $foreign crt

fn crt_fclose(fp &void) int $foreign crt 'fclose'

fn crt_fread(ptr &void, size usize, nmemb usize, stream &void) usize $foreign crt 'fread'

fn crt_fwrite(ptr &void, size usize, nmemb usize, stream &void) usize $foreign crt 'fwrite'

fn crt_fseek(stream &void, offset isize, whence int) int $foreign crt 'fseek'

fn crt_ftell(stream &void) i64 $foreign crt 'ftell'

fn crt_rewind(stream &void) $foreign crt 'rewind'

fn crt_feof(stream &void) int $foreign crt 'feof'

fn crt_ferror(stream &void) int $foreign crt 'ferror'

// errno access
fn __errno_location() &int $foreign libc

fn c_errno_error() &int $foreign libc '__error'

fn crt_errno() &int $foreign crt '_errno'

// __errno_ptr returns a pointer to the calling thread's C `errno`
fn __errno_ptr() &int {
	$if @os.linux || @os.android {
		return __errno_location()
	} $else $if @os.macos || @os.freebsd || @os.openbsd {
		return c_errno_error()
	} $else $if @os.windows {
		return crt_errno()
	}
	return nil
}

// TODO: needs a C header parser:
// C `<stdio.h>` `SEEK_END`, and `EINTR`
c_seek_end :: 2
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

// vfopen returns an opened C file (`FILE *`) for `path` in `mode`, or an error on failure.
pub fn vfopen(path string, mode string, a mem.Allocator) !&void {
	if path == '' {
		return error('vfopen called with ""')
	}
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		wfp :: _wfopen(path.to_wide(allocator: alloc), mode.to_wide(allocator: alloc))
		if wfp == nil {
			return error('failed to open file "${path}"')
		}
		return wfp
	} $else {
		fp :: c_fopen(&char(path.str), &char(mode.str))
		if fp == nil {
			return error('failed to open file "${path}"')
		}
		return fp
	}
}

// __fclose closes `fp` and returns `0` on success.
fn __fclose(fp &void) int {
	$if @os.windows {
		return crt_fclose(fp)
	} $else {
		return c_fclose(fp)
	}
}

// __fread reads `nmemb` items of `size` bytes from `stream` into `ptr`.
// __fread returns the actuall amount of items read.
fn __fread(ptr &void, size usize, nmemb usize, stream &void) usize {
	$if @os.windows {
		return crt_fread(ptr, size, nmemb, stream)
	} $else {
		return c_fread(ptr, size, nmemb, stream)
	}
}

// __fwrite writes `nmemb` items of `size` bytes from `ptr` to `stream`
// __fwrite returns the actual amount of items written.
fn __fwrite(ptr &void, size usize, nmemb usize, stream &void) usize {
	$if @os.windows {
		return crt_fwrite(ptr, size, nmemb, stream)
	} $else {
		return c_fwrite(ptr, size, nmemb, stream)
	}
}

// __fseek repositions `stream` to `offset` relative to `whence`.
// __fseek returns `0` on success.
fn __fseek(stream &void, offset isize, whence int) int {
	$if @os.windows {
		return crt_fseek(stream, offset, whence)
	} $else {
		return c_fseek(stream, offset, whence)
	}
}

// __ftell returns the current position of `stream`, or a negative value on error.
fn __ftell(stream &void) i64 {
	$if @os.windows {
		return crt_ftell(stream)
	} $else {
		return c_ftell(stream)
	}
}

// __rewind sets the position of `stream` back to the start.
fn __rewind(stream &void) {
	$if @os.windows {
		crt_rewind(stream)
	} $else {
		c_rewind(stream)
	}
}

// __feof returns a `!= 0` value when the end of (EOF) `stream` has been reached.
fn __feof(stream &void) int {
	$if @os.windows {
		return crt_feof(stream)
	} $else {
		return c_feof(stream)
	}
}

// __ferror returns a `!= 0` value if the error indicator of `stream` is set.
fn __ferror(stream &void) int {
	$if @os.windows {
		return crt_ferror(stream)
	} $else {
		return c_ferror(stream)
	}
}

// __find_cfile_size returns the byte size of the open file `fp` by seeking to its end.
// NOTE: Musl's `fseek` returns -1 for virtual files, while Glibc's returns 0.
fn __find_cfile_size(fp &void) !int {
	cseek :: __fseek(fp, isize(0), c_seek_end)
	raw_fsize :: __ftell(fp)
	if raw_fsize != 0 && cseek != 0 {
		return error('fseek failed')
	}
	if cseek != 0 && raw_fsize < 0 {
		return error('ftell failed')
	}
	len :: int(raw_fsize)
	// For files > 2GB, `ftell` can return values that, cast to `int`, become negative.
	if i64(len) < raw_fsize {
		return error('int(${raw_fsize}) cast results in ${len}')
	}
	__rewind(fp)
	return len
}

// __slurp_file reads all of `fp` in `c_file_buf_size` chunks, *without* relying on a file size.
// __slurp_file can be used for zero sized files, virtual filesystem like `/proc/cpuinfo` etc.
fn __slurp_file(fp &void, a mem.Allocator) []u8 {
	res := []u8{cap: c_file_buf_size, @allocator: a}
	buf :: a.alloc(u64(c_file_buf_size))
	pbuf :: &u8(buf)
	for {
		n :: int(__fread(buf, usize(1), usize(c_file_buf_size), fp))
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
		__fclose(fp)
	}
	fsize :: __find_cfile_size(fp)!
	if fsize == 0 {
		return __slurp_file(fp, alloc)
	}
	res := []u8{len: fsize, @allocator: alloc}
	nr_read :: int(__fread(res.data, usize(1), usize(fsize), fp))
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
		__fclose(fp)
	}
	allocate :: __find_cfile_size(fp)!
	if allocate == 0 {
		b :: __slurp_file(fp, alloc)
		return __bytes_to_string(b, alloc)
	}
	buf :: alloc.alloc(u64(allocate + 1))
	str :: &u8(buf)
	nelements :: int(__fread(buf, usize(1), usize(allocate), fp))
	is_eof :: __feof(fp)
	is_error :: __ferror(fp)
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

// __write_full_buffer writes all of `buffer_len` bytes of `buffer` to `fp`, looping until done.
fn __write_full_buffer(fp &void, buffer &void, buffer_len usize, a mem.Allocator) ! {
	if buffer_len <= usize(0) {
		return
	}
	alloc :: __pick_allocator(a, context.@allocator)
	perrno :: __errno_ptr()
	ptr := &u8(buffer)
	remaining := i64(buffer_len)
	for remaining > 0 {
		perrno[0] = 0
		x :: i64(__fwrite(ptr, usize(1), usize(remaining), fp))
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
		__fclose(fp)
	}
	__write_full_buffer(fp, text.str, usize(text.len), alloc)!
}

// write_bytes writes all the `bytes` to `path`.
// NOTE: write_bytes will overwrite `path` if it already exists.
pub fn write_bytes(path string, bytes []u8, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: vfopen(path, 'wb', alloc)!
	defer {
		__fclose(fp)
	}
	__write_full_buffer(fp, bytes.data, usize(bytes.len), alloc)!
}
