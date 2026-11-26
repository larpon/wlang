// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

// read_text returns the contents of asset `path` as a string.
pub fn read_text(path string, a mem.Allocator) !string {
	bytes :: read_bytes(path, a)!
	return string{
		str: &u8(bytes.data)
		len: u32(bytes.len)
	}
}

// Android reads assets from the APK, other platforms from an `assets` dir
$if @os.android {
	$load './asset_android.w'
} $else {
	$load './asset_files.w'
}
