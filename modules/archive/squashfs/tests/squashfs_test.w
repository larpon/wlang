$test {
	backends: c
	os: nix
}
$import mem
$import os
$import archive.squashfs
$import encoding.binary

fn make_tree(root string, a mem.Allocator) string {
	dir := os.join_path_single(root, 'tree', a)
	os.mkdir_all(os.join_path(dir, 'usr', 'bin', a), allocator: a) or { panic(err.msg()) }
	os.mkdir_all(os.join_path(dir, 'usr', 'share', 'empty', a), allocator: a) or { panic(err.msg()) }
	big := []u8{len: 300000, @allocator: a}
	for i in 0..big.len {
		big[i] = u8(i * 7 % 251)
	}
	os.write_bytes(os.join_path(dir, 'usr', 'big.bin', a), big, a) or { panic(err.msg()) }
	os.write_file(os.join_path(dir, 'usr', 'bin', 'app', a), '#!/bin/sh\necho hi\n', a) or { panic(err.msg()) }
	os.chmod(os.join_path(dir, 'usr', 'bin', 'app', a), 0o755) or { panic(err.msg()) }
	os.write_file(os.join_path_single(dir, 'empty.txt', a), '', a) or { panic(err.msg()) }
	os.write_file(os.join_path_single(dir, 'a.desktop', a), '[Desktop Entry]\nName=A\n', a) or { panic(err.msg()) }
	os.symlink('usr/bin/app', os.join_path_single(dir, 'AppRun', a), a) or { panic(err.msg()) }
	return dir
}

fn test_superblock() ! {
	a := mem.default_allocator()
	root := os.join_path_single(os.w_tmp_dir(a), 'w_squashfs_sb_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(root, a) or {}
	}
	image := squashfs.from_dir(make_tree(root, a), mtime: 1700000000)!
	assert image.len % 4096 == 0
	assert binary.read_le_u32(image, 0) == squashfs.c_magic
	assert binary.read_le_u32(image, 4) == 10 // inodes: 5 dirs, 4 files, 1 symlink
	assert binary.read_le_u32(image, 8) == 1700000000
	assert binary.read_le_u32(image, 12) == squashfs.c_block_size
	assert binary.read_le_u16(image, 20) == squashfs.c_compression_zstd
	assert binary.read_le_u16(image, 28) == 4
	bytes_used := binary.read_le_u64(image, 40)
	assert bytes_used <= u64(image.len) && bytes_used > 300000
	// same tree gives same image
	assert squashfs.from_dir(os.join_path_single(root, 'tree', a), mtime: 1700000000)! == image
	squashfs.from_dir(os.join_path_single(root, 'missing', a)) or {
		assert err.msg().contains('is not a directory')
		return
	}
	assert false
}

fn test_7z_reads_the_image() ! {
	a := mem.default_allocator()
	seven_zip := os.find_abs_path_of_executable('7z', a) or { panic('`7z` not found, install 7-Zip') }
	root := os.join_path_single(os.w_tmp_dir(a), 'w_squashfs_7z_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(root, a) or {}
	}
	tree := make_tree(root, a)
	image_path := os.join_path_single(root, 'image.squashfs', a)
	os.write_bytes(image_path, squashfs.from_dir(tree)!, a)!
	out := os.join_path_single(root, 'out', a)
	res := os.execute('${seven_zip} x -y -o${out} ${image_path}'@(a), a)
	assert res.exit_code == 0, res.output
	for rel in ['usr/big.bin', 'usr/bin/app', 'empty.txt', 'a.desktop'] {
		assert os.read_bytes(os.join_path_single(out, rel, a), a)! == os.read_bytes(os.join_path_single(tree, rel, a), a)!, rel
	}
	assert os.is_dir(os.join_path(out, 'usr', 'share', 'empty', a), a)
	assert os.is_executable(os.join_path(out, 'usr', 'bin', 'app', a), a)
	assert os.readlink(os.join_path_single(out, 'AppRun', a), a)! == 'usr/bin/app'
}
