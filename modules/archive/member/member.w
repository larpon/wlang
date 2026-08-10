// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// TODO: make it possible to rename this to path/path.w
$import mem

c_slash :: u8(0x2F)

c_backslash :: u8(0x5C)

// join returns `dir + "/" + name`, allocated via `a`.
pub fn join(dir string, name string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	dn :: int(dir.len)
	nn :: int(name.len)
	// Do not double separator
	sep := 1
	if dn > 0 {
		last :: (&u8(dir.str))[dn - 1]
		if last == c_slash || last == c_backslash {
			sep = 0
		}
	}
	if dn == 0 {
		return name.substr(0, nn, alloc)
	}
	total :: dn + sep + nn
	buf := &u8(alloc.alloc(u64(total + 1)))
	mem.memcpy(buf, dir.str, isize(dn))
	if sep == 1 {
		buf[dn] = c_slash
	}
	if nn > 0 {
		mem.memcpy(buf + (dn + sep), name.str, isize(nn))
	}
	buf[total] = 0
	return string{
		str: buf
		len: u32(total)
	}
}

// parent returns the directory part of `p`, or an empty string if none.
pub fn parent(p string, a mem.Allocator) string {
	n :: int(p.len)
	b :: &u8(p.str)
	cut := -1
	for i in 0..n {
		if b[i] == c_slash || b[i] == c_backslash {
			cut = i
		}
	}
	if cut <= 0 {
		return p.substr(0, 0, a)
	}
	return p.substr(0, cut, a)
}
