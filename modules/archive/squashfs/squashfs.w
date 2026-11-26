// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

// `squashfs` writes SquashFS 4.0 images of a directory.
// It can do the same as `mksquashfs <dir> <image> -noI -noD -noF -no-xattrs`
//
// ```w
// image := squashfs.from_dir('AppDir')!
// os.write_bytes('app.squashfs', image)!
// ```
//
// NOTE: all data and metadata blocks are stored uncompressed, files are owned by root and have mode 0755 if
// executable and 0644 otherwise, there are no fragments, extended attributes, hard links or device files

pub c_magic :: u32(0x73717368) // `hsqs`
pub c_block_size :: u32(131072) // size of a data block
pub c_compression_gzip :: u16(1) // compression id of gzip
pub c_compression_zstd :: u16(6) // compression id of zstd

c_block_log :: u16(17) // log2 of `c_block_size`
c_metadata_block_size :: 8192 // uncompressed size of a metadata block
c_metadata_uncompressed :: u16(0x8000) // header bit of an uncompressed metadata block
c_data_uncompressed :: u32(0x1000000) // size bit of an uncompressed data block
c_no_fragment :: u32(0xffffffff) // fragment index of a file without fragment
c_no_table :: u64(0xffffffffffffffff) // start of an absent table
c_superblock_size :: 96
c_flags :: u16(0x0001 | 0x0002 | 0x0008 | 0x0010 | 0x0200 | 0x0800) // uncompressed inodes, data, fragments and ids, no fragments and no xattrs
c_type_dir :: u16(1) // basic directory inode
c_type_file :: u16(2) // basic file inode
c_type_symlink :: u16(3) // basic symlink inode

@[params]
pub struct Config {
	compression u16 = c_compression_zstd // compression id of the superblock, no block is compressed
	mtime       u32 // modification time of the image and all inodes
	allocator   mem.Allocator
}

enum NodeKind {
	dir
	file
	symlink
}

struct Node {
	kind      NodeKind
	name      string
	path      string // path on disk
	target    string // target of a symlink
	children  []int // indexes in `Image.nodes`, sorted by name
	parent    int
	number    u32 // inode number
	inode_ref u64 // `<metadata block start> << 16 | <offset in the block>` in the inode table
	data      []u8 // content of a file
	data_at   u64 // position of the first data block of a file
	blocks    []u32 // sizes of the data blocks of a file
}

struct Image {
	nodes     []Node
	out       []u8
	inodes    MetadataWriter
	dirs      MetadataWriter
	config    Config
	allocator mem.Allocator
}

// MetadataWriter writes a metadata table of uncompressed metadata blocks.
struct MetadataWriter {
	blocks  []u8 // written blocks with their headers
	pending []u8 // content of the block being written
}

// from_dir returns a SquashFS image of the directory `dir` and all files, directories and symlinks in it.
pub fn from_dir(dir string, config Config) ![]u8 {
	a := __pick_allocator(config.allocator, context.@allocator)
	if !os.is_dir(dir, a) {
		return error('squashfs: "${dir}" is not a directory'@error)
	}
	img := Image{
		nodes:     []Node{@allocator: a}
		out:       []u8{len: c_superblock_size, @allocator: a}
		inodes:    make_metadata_writer(a)
		dirs:      make_metadata_writer(a)
		config:    config
		allocator: a
	}
	img.nodes << Node{
		kind:     .dir
		path:     dir
		children: []int{@allocator: a}
		parent:   -1
	}
	img.scan(0)!
	// inode numbers in post order, children before their directory, so the root is the last
	number := u32(0)
	img.number_nodes(0, &number)
	for i in 0..img.nodes.len {
		if img.nodes[i].kind == .file {
			img.write_data(i)
		}
	}
	img.write_inodes(0)!
	inode_table_start := u64(img.out.len)
	put_bytes(&img.out, img.inodes.finish())
	directory_table_start := u64(img.out.len)
	put_bytes(&img.out, img.dirs.finish())
	// no fragment table /  index is empty
	fragment_table_start := u64(img.out.len)
	// id table has one id (0, root) in 1 metadata block
	id_block_start := u64(img.out.len)
	put_u16(&img.out, 4 | c_metadata_uncompressed)
	put_u32(&img.out, 0)
	id_table_start := u64(img.out.len)
	put_u64(&img.out, id_block_start)
	bytes_used := u64(img.out.len)
	img.write_superblock(SuperblockStarts{
		root_inode_ref:        img.nodes[0].inode_ref
		bytes_used:            bytes_used
		id_table_start:        id_table_start
		inode_table_start:     inode_table_start
		directory_table_start: directory_table_start
		fragment_table_start:  fragment_table_start
		inode_count:           number
	})

	// padded images to 4 KiB like `mksquashfs` does
	for img.out.len % 4096 != 0 {
		img.out << 0
	}
	return img.out
}

// scan adds the entries of the directory node `index` to `img.nodes` recursively.
fn (img &Image) scan(index int) ! {
	a := img.allocator
	dir := img.nodes[index].path
	names := os.ls(dir, a)!
	names.sort()
	for name in names {
		path := os.join_path_single(dir, name, a)
		child := Node{
			name:     name
			path:     path
			children: []int{@allocator: a}
			parent:   index
		}
		if os.is_link(path, a) {
			child.kind = .symlink
			child.target = os.readlink(path, a)!
		} else if os.is_dir(path, a) {
			child.kind = .dir
		} else {
			child.kind = .file
			child.data = os.read_bytes(path, a)!
		}
		img.nodes[index].children << img.nodes.len
		img.nodes << child
		if child.kind == .dir {
			img.scan(img.nodes.len - 1)!
		}
	}
}

fn (img &Image) number_nodes(index int, number &u32) {
	for child in img.nodes[index].children {
		img.number_nodes(child, number)
	}
	*number += 1
	img.nodes[index].number = *number
}

fn (img &Image) write_data(index int) {
	a := img.allocator
	data := img.nodes[index].data
	img.nodes[index].data_at = u64(img.out.len)
	img.nodes[index].blocks = []u32{@allocator: a}
	for start := 0; start < data.len; start += int(c_block_size) {
		end := if start + int(c_block_size) < data.len { start + int(c_block_size) } else { data.len }
		put_bytes(&img.out, data.slice_view(start, end))
		size := u32(end - start) | c_data_uncompressed
		img.nodes[index].blocks << size
	}
}

fn (img &Image) write_inodes(index int) ! {
	for child in img.nodes[index].children {
		img.write_inodes(child)!
	}
	a := img.allocator
	node := img.nodes[index]
	inode := []u8{@allocator: a}
	match node.kind {
		.file {
			mode := if os.is_executable(node.path, a) { u16(0o755) } else { u16(0o644) }
			put_inode_header(&inode, c_type_file, mode, img.config.mtime, node.number)
			put_u32(&inode, u32(node.data_at))
			put_u32(&inode, c_no_fragment)
			put_u32(&inode, 0)
			put_u32(&inode, u32(node.data.len))
			for size in node.blocks {
				put_u32(&inode, size)
			}
		}
		.symlink {
			put_inode_header(&inode, c_type_symlink, 0o777, img.config.mtime, node.number)
			put_u32(&inode, 1)
			put_u32(&inode, u32(node.target.len))
			put_bytes(&inode, node.target.bytes(a))
		}
		.dir {
			listing_ref := img.dirs.position()
			listing_size := img.write_listing(index)
			if listing_size + 3 > 0xffff {
				return error('squashfs: directory "${node.path}" has too many entries'@error)
			}
			subdirs := 0
			for child in node.children {
				if img.nodes[child].kind == .dir {
					subdirs++
				}
			}
			parent := if node.parent < 0 { u32(img.nodes.len + 1) } else { img.nodes[node.parent].number }
			put_inode_header(&inode, c_type_dir, 0o755, img.config.mtime, node.number)
			put_u32(&inode, u32(listing_ref >> 16))
			put_u32(&inode, u32(2 + subdirs))
			put_u16(&inode, u16(listing_size + 3))
			put_u16(&inode, u16(listing_ref & 0xffff))
			put_u32(&inode, parent)
		}
	}
	img.nodes[index].inode_ref = img.inodes.write(inode)
}

// write_listing writes the directory entries of the directory node `index` and returns total size in bytes.
fn (img &Image) write_listing(index int) int {
	a := img.allocator
	children := img.nodes[index].children
	listing := []u8{@allocator: a}
	i := 0
	for i < children.len {
		first := img.nodes[children[i]]
		block := first.inode_ref >> 16
		count := 0
		for i + count < children.len && count < 256 {
			child := img.nodes[children[i + count]]
			delta := i64(child.number) - i64(first.number)
			if child.inode_ref >> 16 != block || delta < -32768 || delta > 32767 {
				break
			}
			count++
		}
		put_u32(&listing, u32(count - 1))
		put_u32(&listing, u32(block))
		put_u32(&listing, first.number)
		for k in 0..count {
			child := img.nodes[children[i + k]]
			put_u16(&listing, u16(child.inode_ref & 0xffff))
			put_u16(&listing, u16(i16(i64(child.number) - i64(first.number))))
			put_u16(&listing, match child.kind {
				.dir { c_type_dir }
				.file { c_type_file }
				.symlink { c_type_symlink }
			})
			put_u16(&listing, u16(child.name.len - 1))
			put_bytes(&listing, child.name.bytes(a))
		}
		i += count
	}
	img.dirs.write(listing)
	return listing.len
}

struct SuperblockStarts {
	root_inode_ref        u64
	bytes_used            u64
	id_table_start        u64
	inode_table_start     u64
	directory_table_start u64
	fragment_table_start  u64
	inode_count           u32
}

fn (img &Image) write_superblock(s SuperblockStarts) {
	a := img.allocator
	sb := []u8{cap: c_superblock_size, @allocator: a}
	put_u32(&sb, c_magic)
	put_u32(&sb, s.inode_count)
	put_u32(&sb, img.config.mtime)
	put_u32(&sb, c_block_size)
	put_u32(&sb, 0) // fragment entries
	put_u16(&sb, img.config.compression)
	put_u16(&sb, c_block_log)
	put_u16(&sb, c_flags)
	put_u16(&sb, 1) // ids
	put_u16(&sb, 4) // major version
	put_u16(&sb, 0) // minor version
	put_u64(&sb, s.root_inode_ref)
	put_u64(&sb, s.bytes_used)
	put_u64(&sb, s.id_table_start)
	put_u64(&sb, c_no_table) // xattr id table
	put_u64(&sb, s.inode_table_start)
	put_u64(&sb, s.directory_table_start)
	put_u64(&sb, s.fragment_table_start)
	put_u64(&sb, c_no_table) // export table
	for i, b in sb {
		img.out[i] = b
	}
}

fn make_metadata_writer(a mem.Allocator) MetadataWriter {
	return MetadataWriter{
		blocks:  []u8{@allocator: a}
		pending: []u8{@allocator: a}
	}
}

fn (m &MetadataWriter) position() u64 {
	return u64(m.blocks.len) << 16 | u64(m.pending.len)
}

fn (m &MetadataWriter) write(data []u8) u64 {
	ref := m.position()
	for b in data {
		m.pending << b
		if m.pending.len == c_metadata_block_size {
			m.flush()
		}
	}
	return ref
}

fn (m &MetadataWriter) flush() {
	if m.pending.len == 0 {
		return
	}
	put_u16(&m.blocks, u16(m.pending.len) | c_metadata_uncompressed)
	put_bytes(&m.blocks, m.pending)
	m.pending.clear()
}

fn (m &MetadataWriter) finish() []u8 {
	m.flush()
	return m.blocks
}

fn put_inode_header(out &[]u8, kind u16, mode u16, mtime u32, number u32) {
	put_u16(out, kind)
	put_u16(out, mode)
	put_u16(out, 0) // uid index
	put_u16(out, 0) // gid index
	put_u32(out, mtime)
	put_u32(out, number)
}

fn put_bytes(out &[]u8, data []u8) {
	for b in data {
		out << b
	}
}

fn put_u16(out &[]u8, v u16) {
	out << u8(v)
	out << u8(v >> 8)
}

fn put_u32(out &[]u8, v u32) {
	for i in 0..4 {
		out << u8(v >> (8 * u32(i)))
	}
}

fn put_u64(out &[]u8, v u64) {
	for i in 0..8 {
		out << u8(v >> (8 * u64(i)))
	}
}
