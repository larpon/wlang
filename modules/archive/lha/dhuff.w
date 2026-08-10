// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

c_dyn_nchar :: 256 + 60 - c_threshold + 1

c_dyn_nmax_lh1 :: c_dyn_nchar

c_dyn_nmax_lh2 :: 286

// c_dyn_maxmatch_lh1 is the longest match of `-lh1-`
c_dyn_maxmatch_lh1 :: 60

c_dyn_treesize_c :: c_dyn_nchar * 2

c_dyn_treesize_p :: 128 * 2

c_dyn_treesize :: c_dyn_treesize_c + c_dyn_treesize_p

c_dyn_root_c :: 0

c_dyn_root_p :: c_dyn_treesize_c

c_dyn_rebuild :: 0x8000

c_dyn_max_bits :: 64

// NOTE: arrays are heap allocates instead of fixed-size because of the bytecode VM stack... :(
struct DynTree {
	child     &i32
	parent    &i32
	block     &i32
	edge      &i32
	stock     &i32
	snode     &i32
	freq      &u16
	path      &u8 // scratch

	avail     int
	n1        int // escape symbol
	nmax      int
	total_p   int
	most_p    int
	nn        int
	next      u64 // size at which offset tree grows

	allocator mem.Allocator
}

// new_dyn_tree allocates a `DynTree` only needed for `-lh1-` and `-lh2-`
fn new_dyn_tree(a mem.Allocator) !&DynTree {
	n :: u64(c_dyn_treesize) * u64(4)
	child := &i32(a.alloc(n))
	parent := &i32(a.alloc(n))
	block := &i32(a.alloc(n))
	edge := &i32(a.alloc(n))
	stock := &i32(a.alloc(n))
	snode := &i32(a.alloc(u64(c_dyn_treesize / 2) * u64(4)))
	freq := &u16(a.alloc(u64(c_dyn_treesize) * u64(2)))
	path := &u8(a.alloc(u64(c_dyn_max_bits)))
	t := &DynTree{
		child:      child
		parent:     parent
		block:      block
		edge:       edge
		stock:      stock
		snode:      snode
		freq:       freq
		path:       path
		avail:      0
		n1:         0
		nmax:       0
		total_p:    0
		most_p:     0
		nn:         0
		next:       u64(0)
		allocator:  a
		@allocator: a
	}
	if child == nil || parent == nil || block == nil || edge == nil || stock == nil || snode == nil || freq == nil
		|| path == nil {
		t.free()
		return error('lha: can not allocate Huffman tree', code: c_err_io)
	}
	return t
}

// free free up all `t`'s resources including `t` itself.
fn (t &DynTree) free() {
	a :: t.allocator
	if t.child != nil {
		a.free(t.child)
		t.child = nil
	}
	if t.parent != nil {
		a.free(t.parent)
		t.parent = nil
	}
	if t.block != nil {
		a.free(t.block)
		t.block = nil
	}
	if t.edge != nil {
		a.free(t.edge)
		t.edge = nil
	}
	if t.stock != nil {
		a.free(t.stock)
		t.stock = nil
	}
	if t.snode != nil {
		a.free(t.snode)
		t.snode = nil
	}
	if t.freq != nil {
		a.free(t.freq)
		t.freq = nil
	}
	if t.path != nil {
		a.free(t.path)
		t.path = nil
	}
	a.free(t)
}

fn (t &DynTree) start_c(nmax int, maxmatch int) {
	t.nmax = nmax
	t.n1 = if nmax >= 256 + maxmatch - c_threshold + 1 { 512 } else { nmax - 1 }
	for i in 0..c_dyn_treesize_c {
		t.stock[i] = i32(i)
		t.block[i] = i32(0)
	}
	j := nmax * 2 - 2
	for i in 0..nmax {
		t.freq[j] = u16(1)
		t.child[j] = i32(~i)
		t.snode[i] = i32(j)
		t.block[j] = i32(1)
		j--
	}
	t.avail = 2
	t.edge[1] = i32(nmax - 1)
	i := nmax * 2 - 2
	for j >= 0 {
		f :: int(t.freq[i]) + int(t.freq[i - 1])
		t.freq[j] = u16(f)
		t.child[j] = i32(i)
		t.parent[i] = i32(j)
		t.parent[i - 1] = i32(j)
		if f == int(t.freq[j + 1]) {
			t.block[j] = t.block[j + 1]
		} else {
			t.block[j] = t.stock[t.avail]
			t.avail++
		}
		t.edge[int(t.block[j])] = i32(j)
		i = i - 2
		j--
	}
}

fn (t &DynTree) start_p(dicbit int) {
	t.freq[c_dyn_root_p] = u16(1)
	t.child[c_dyn_root_p] = i32(~c_dyn_nchar)
	t.snode[c_dyn_nchar] = i32(c_dyn_root_p)
	t.block[c_dyn_root_p] = t.stock[t.avail]
	t.avail++
	t.edge[int(t.block[c_dyn_root_p])] = i32(c_dyn_root_p)
	t.most_p = c_dyn_root_p
	t.total_p = 0
	t.nn = 1 << dicbit
	t.next = u64(64)
}

fn (t &DynTree) reconst(start int, end int) {
	j := start
	for i in start..end {
		k :: int(t.child[i])
		if k < 0 {
			t.freq[j] = u16((int(t.freq[i]) + 1) / 2)
			t.child[j] = i32(k)
			j++
		}
		b :: int(t.block[i])
		if int(t.edge[b]) == i {
			t.avail--
			t.stock[t.avail] = i32(b)
		}
	}
	j--
	i := end - 1
	l := end - 2
	for i >= start {
		for i >= l {
			t.freq[i] = t.freq[j]
			t.child[i] = t.child[j]
			i--
			j--
		}
		f :: int(t.freq[l]) + int(t.freq[l + 1])
		k := start
		for f < int(t.freq[k]) {
			k++
		}
		for j >= k {
			t.freq[i] = t.freq[j]
			t.child[i] = t.child[j]
			i--
			j--
		}
		t.freq[i] = u16(f)
		t.child[i] = i32(l + 1)
		i--
		l = l - 2
	}
	f := 0
	b := 0
	for n in start..end {
		c :: int(t.child[n])
		if c < 0 {
			t.snode[~c] = i32(n)
		} else {
			t.parent[c] = i32(n)
			t.parent[c - 1] = i32(n)
		}
		g :: int(t.freq[n])
		if g == f {
			t.block[n] = i32(b)
		} else {
			b = int(t.stock[t.avail])
			t.avail++
			t.block[n] = i32(b)
			t.edge[b] = i32(n)
			f = g
		}
	}
}

fn (t &DynTree) swap_inc(p int) int {
	n := p
	b := int(t.block[n])
	q :: int(t.edge[b])
	adjust := false
	if q != n {
		r :: int(t.child[n])
		s :: int(t.child[q])
		t.child[n] = i32(s)
		t.child[q] = i32(r)
		if r >= 0 {
			t.parent[r] = i32(q)
			t.parent[r - 1] = i32(q)
		} else {
			t.snode[~r] = i32(q)
		}
		if s >= 0 {
			t.parent[s] = i32(n)
			t.parent[s - 1] = i32(n)
		} else {
			t.snode[~s] = i32(n)
		}
		n = q
		adjust = true
	} else if b == int(t.block[n + 1]) {
		adjust = true
	}
	if adjust {
		t.edge[b] = t.edge[b] + i32(1)
		t.freq[n] = t.freq[n] + u16(1)
		if t.freq[n] == t.freq[n - 1] {
			t.block[n] = t.block[n - 1]
		} else {
			// new block
			t.block[n] = t.stock[t.avail]
			t.avail++
			t.edge[int(t.block[n])] = i32(n)
		}
	} else {
		t.freq[n] = t.freq[n] + u16(1)
		if t.freq[n] == t.freq[n - 1] {
			t.avail--
			t.stock[t.avail] = i32(b)
			t.block[n] = t.block[n - 1]
		}
	}
	return int(t.parent[n])
}

fn (t &DynTree) update_c(p int) {
	if int(t.freq[c_dyn_root_c]) == c_dyn_rebuild {
		t.reconst(0, t.nmax * 2 - 1)
	}
	t.freq[c_dyn_root_c] = t.freq[c_dyn_root_c] + u16(1)
	q := int(t.snode[p])
	for {
		q = t.swap_inc(q)
		if q == c_dyn_root_c {
			break
		}
	}
}

fn (t &DynTree) update_p(p int) {
	if t.total_p == c_dyn_rebuild {
		t.reconst(c_dyn_root_p, t.most_p + 1)
		t.total_p = int(t.freq[c_dyn_root_p])
		t.freq[c_dyn_root_p] = u16(0xFFFF)
	}
	q := int(t.snode[p + c_dyn_nchar])
	for q != c_dyn_root_p {
		q = t.swap_inc(q)
	}
	t.total_p++
}

fn (t &DynTree) make_new_node(p int) {
	r :: t.most_p + 1
	q :: r + 1
	t.child[r] = t.child[t.most_p]
	t.snode[~int(t.child[r])] = i32(r)
	t.child[q] = i32(~(p + c_dyn_nchar))
	t.child[t.most_p] = i32(q)
	t.freq[r] = t.freq[t.most_p]
	t.freq[q] = u16(0)
	t.block[r] = t.block[t.most_p]
	if t.most_p == c_dyn_root_p {
		t.freq[c_dyn_root_p] = u16(0xFFFF)
		t.edge[int(t.block[c_dyn_root_p])] = t.edge[int(t.block[c_dyn_root_p])] + i32(1)
	}
	t.parent[r] = i32(t.most_p)
	t.parent[q] = i32(t.most_p)
	t.block[q] = t.stock[t.avail]
	t.avail++
	t.edge[int(t.block[q])] = i32(q)
	t.snode[p + c_dyn_nchar] = i32(q)
	t.most_p = q
	t.update_p(p)
}

fn (t &DynTree) grow_p(produced u64) {
	for produced > t.next {
		t.make_new_node(int(t.next / u64(64)))
		t.next = t.next + u64(64)
		if t.next >= u64(t.nn) {
			t.next = u64(0xFFFFFFFF)
		}
	}
}

fn (t &DynTree) code_of(sym int, root int) !int {
	n := int(t.snode[sym])
	cnt := 0
	for n != root {
		if cnt >= c_dyn_max_bits {
			return error('lha: Huffman tree grew past ${c_dyn_max_bits} bits'@error, code: c_err_generic)
		}
		t.path[cnt] = u8(n & 1)
		cnt++
		n = int(t.parent[n])
	}
	// Collected leaf first
	i := 0
	j := cnt - 1
	for i < j {
		a :: t.path[i]
		t.path[i] = t.path[j]
		t.path[j] = a
		i++
		j--
	}
	return cnt
}

fn (d &Decoder) walk_dyn(root int) !int {
	t :: d.dyn
	c := int(t.child[root])
	steps := 0
	for c > 0 {
		d.need(1)!
		bit :: d.peek(1)
		d.drop(1)
		c = int(t.child[c - bit])
		steps++
		if steps > c_dyn_treesize {
			return error('lha: Huffman tree in compressed data seems infinite', code: c_err_bad_format)
		}
	}
	return ~c
}

fn (d &Decoder) decode_c_dyn() !int {
	c := d.walk_dyn(c_dyn_root_c)!
	if c < 0 || c >= d.dyn.nmax {
		return error('lha: Huffman tree yielded out of range symbol ${c}'@error, code: c_err_bad_format)
	}
	d.dyn.update_c(c)
	if c == d.dyn.n1 {
		c = c + d.bits(8)!
	}
	return c
}

fn (d &Decoder) decode_p_dyn() !int {
	d.dyn.grow_p(d.produced)
	c := d.walk_dyn(c_dyn_root_p)!
	c = c - c_dyn_nchar
	if c < 0 || c >= c_dyn_treesize_p {
		return error('lha: offset tree yielded out of range ${c}'@error, code: c_err_bad_format)
	}
	d.dyn.update_p(c)
	return (c << 6) + d.bits(6)!
}
