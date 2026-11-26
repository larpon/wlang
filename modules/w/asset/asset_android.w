// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import android
$import mem

libandroid_asset :: $system_library 'libandroid'
$c libandroid_asset {
	#include <android/asset_manager.h>
	$flag .ld -landroid
}

fn AAssetManager_open(manager &void, file_name &char, mode int) &void $foreign libandroid_asset
fn AAsset_getLength64(asset &void) i64 $foreign libandroid_asset
fn AAsset_read(asset &void, buf &void, count usize) int $foreign libandroid_asset
fn AAsset_close(asset &void) $foreign libandroid_asset

c_asset_mode_buffer :: 3 // AASSET_MODE_BUFFER

// read_bytes returns the contents of asset `path` of the APK.
pub fn read_bytes(path string, a mem.Allocator) ![]u8 {
	// an interpolated string ends with a 0 byte
	c_path :: '${path}'@(context.temp_allocator)
	asset :: AAssetManager_open(android.asset_manager(), &char(c_path.str), c_asset_mode_buffer)
	if asset == nil {
		return error('asset: `${path}` is not in the APK'@error)
	}
	length :: AAsset_getLength64(asset)
	if length < 0 {
		AAsset_close(asset)
		return error('asset: `${path}` has no length'@error)
	}
	bytes := []u8{len: int(length), @allocator: a}
	offset := 0
	for offset < bytes.len {
		read_count :: AAsset_read(asset, &u8(bytes.data) + offset, usize(bytes.len - offset))
		if read_count <= 0 {
			AAsset_close(asset)
			bytes.free()
			return error('asset: reading `${path}` failed at byte ${offset} of ${length}'@error)
		}
		offset += read_count
	}
	AAsset_close(asset)
	return bytes
}
