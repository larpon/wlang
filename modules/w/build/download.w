// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import crypto.sha1
$import encoding.hex

// TODO: check if this needs `pub`...
pub fn downloader_name(a mem.Allocator) string {
	// TODO: when we have `net.http` TLS support or openssl support is in fix this ...
	for name in ['curl', 'wget'] {
		path := os.find_abs_path_of_executable(name, a) or { continue }
		return path
	}
	$if @os.windows {
		path := os.find_abs_path_of_executable('powershell.exe', a) or { return 'none found' }
		return path
	} $else {
		return 'none found'
	}
}

// download downloads `url` to `dst`. Downloaded file is written to `<dst>.part` and renamed when complete.
pub fn download(url string, dst string, verbosity int, a mem.Allocator) ! {
	os.mkdir_all(os.dir(dst, a), allocator: a) or {}
	part := '${dst}.part'@(a)
	os.rm(part, a) or {}
	args := []string{@allocator: a}
	curl := os.find_abs_path_of_executable('curl', a) or { '' }
	wget := os.find_abs_path_of_executable('wget', a) or { '' }
	if curl != '' {
		args << curl
		args << '--fail'
		args << '--location'
		args << '--silent'
		args << '--show-error'
		args << '--retry'
		args << '3'
		args << '--output'
		args << part
		args << url
	} else if wget != '' {
		args << wget
		args << '--quiet'
		args << '--tries=3'
		args << '--output-document=${part}'@(a)
		args << url
	} else {
		$if @os.windows {
			ps := os.find_abs_path_of_executable('powershell.exe', a) or {
				return error('no `curl`, `wget` or `powershell.exe` found to download "${url}"'@error)
			}
			args << ps
			args << '-NoProfile'
			args << '-Command'
			args << 'Invoke-WebRequest -Uri "${url}" -OutFile "${part}"'@(a)
		} $else {
			return error('no `curl` or `wget` found to download "${url}"'@error)
		}
	}
	if verbosity > 1 {
		println('Downloading "${url}"...')
	}
	run_or_error(args, verbosity: verbosity, allocator: a) or {
		os.rm(part, a) or {}
		return error('failed to download "${url}": ${err.msg()}'@error)
	}
	os.mv(part, dst, a)!
}

// downloads_dir returns the directory downloads are cached in.
pub fn downloads_dir(a mem.Allocator) string {
	return os.join_path_single(cache_dir(a), 'downloads', a)
}

// file_sha1 returns the SHA-1 of the file `path` as lower case hex, or an empty string.
pub fn file_sha1(path string, a mem.Allocator) string {
	data := os.read_bytes(path, a) or { return '' }
	return hex.encode(sha1.sum(data, a), a)
}

// download_checked returns `dst` if it exists with the SHA-1 `sha1_hex`, else downloads `url` to `dst`.
pub fn download_checked(url string, dst string, sha1_hex string, verbosity int, a mem.Allocator) ! {
	if os.is_file(dst, a) && file_sha1(dst, a) == sha1_hex {
		return
	}
	download(url, dst, verbosity, a)!
	got := file_sha1(dst, a)
	if got != sha1_hex {
		os.rm(dst, a) or {}
		return error('the download of "${url}" has the SHA-1 ${got}, expected ${sha1_hex}'@error)
	}
}
