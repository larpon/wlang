// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.ir

struct LiveInterval {
	start       int = 2147483647
	end         int = -1
	weight      i64
	cross_call  bool
	is_assigned bool
}

struct RegPool {
	gp            []int
	fp            []int
	fp_cross_call bool // `true` if a `fp` register keeps its value over a call
}

// Allocation is the physical registers of the IR registers of a fn, `-1` for a register in its frame slot and for a constant.
struct Allocation {
	phys    []int
	phys_hi []int
}

// allocate returns the physical registers of the IR registers of `f`.
fn allocate(f &ir.Func, remat []bool, pool RegPool, pairs []bool) Allocation {
	al := f.allocator
	n := f.classes.len
	intervals := []LiveInterval{len: n, @allocator: al}
	label_pos := []int{len: f.label_n + 2, init: -1, @allocator: al}
	for i, inst in f.insts {
		if inst.op == .label {
			label_pos[inst.aux] = i
		}
	}
	// a back edge and its target are the range of instructions of a loop
	loops := []int{@allocator: al}
	for i, inst in f.insts {
		if inst.op == .jmp || inst.op == .jz || inst.op == .jnz {
			t := label_pos[inst.aux]
			if t >= 0 && t <= i {
				loops << t
				loops << i
			}
		}
	}
	depth := []int{len: f.insts.len, @allocator: al}
	for k := 0; k < loops.len; k += 2 {
		for i in loops[k]..loops[k + 1] + 1 {
			depth[i]++
		}
	}
	for p in f.params {
		if p.reg >= 0 {
			extend_interval(&intervals[p.reg], -1, 0)
		}
	}
	if f.env_reg >= 0 {
		extend_interval(&intervals[f.env_reg], -1, 0)
	}
	calls := []int{@allocator: al}
	for i, inst in f.insts {
		d := if depth[i] > 6 { 6 } else { depth[i] }
		if inst.op == .call {
			calls << i
			c := f.calls[inst.aux]
			for arg in c.args {
				extend_interval(&intervals[arg.reg], i, d)
			}
			if c.target_reg >= 0 {
				extend_interval(&intervals[c.target_reg], i, d)
			}
			if c.ret_reg >= 0 {
				extend_interval(&intervals[c.ret_reg], i, d)
			}
			continue
		}
		if inst.dst >= 0 {
			extend_interval(&intervals[inst.dst], i, d)
		}
		if inst.a >= 0 {
			extend_interval(&intervals[inst.a], i, d)
		}
		if inst.b >= 0 {
			extend_interval(&intervals[inst.b], i, d)
		}
	}

	bounds := []int{cap: loops.len, @allocator: al}
	for x in loops {
		bounds << x
	}
	for i in 1..bounds.len {
		x := bounds[i]
		k := i - 1
		for k >= 0 && bounds[k] > x {
			bounds[k + 1] = bounds[k]
			k--
		}
		bounds[k + 1] = x
	}
	spanning := []int{@allocator: al}
	for r in 0..n {
		if intervals[r].end >= 0 && has_in_range(bounds, intervals[r].start, intervals[r].end) {
			spanning << r
		}
	}
	changed := true
	for changed {
		changed = false
		for k := 0; k < loops.len; k += 2 {
			t := loops[k]
			j := loops[k + 1]
			for r in spanning {
				interval := intervals[r]
				if (interval.start <= j && interval.end > j) || (interval.start < t && interval.end >= t) {
					if interval.start > t || interval.end < j {
						intervals[r].start = if interval.start < t { interval.start } else { t }
						intervals[r].end = if interval.end > j { interval.end } else { j }
						changed = true
					}
				}
			}
		}
	}
	for r in 0..n {
		c := first_after(calls, intervals[r].start)
		intervals[r].cross_call = c >= 0 && c < intervals[r].end
	}
	order := []int{cap: n, @allocator: al}
	for r in 0..n {
		if intervals[r].end >= 0 && !remat[r] {
			order << r
		}
	}
	// allocator gives registers first to most used registers of deepest loops
	sort_by_weight(&order, intervals, al)
	res := Allocation{
		phys:    []int{len: n, init: -1, @allocator: al}
		phys_hi: []int{len: n, init: -1, @allocator: al}
	}

	// instruction positions, plus 1, that each physical register is taken at. Parameters are at `-1`.
	m := f.insts.len + 1
	gp_taken := []bool{len: pool.gp.len * m, @allocator: al}
	fp_taken := []bool{len: pool.fp.len * m, @allocator: al}
	for r in order {
		lo := intervals[r].start + 1
		hi := intervals[r].end + 1
		if f.classes[r] == .gp {
			first := -1
			for g in 0..pool.gp.len {
				if is_taken(gp_taken, g * m, lo, hi) {
					continue
				}
				if r >= pairs.len || !pairs[r] {
					take(&gp_taken, g * m, lo, hi)
					res.phys[r] = pool.gp[g]
					break
				}
				if first < 0 {
					first = g
					continue
				}
				take(&gp_taken, first * m, lo, hi)
				take(&gp_taken, g * m, lo, hi)
				res.phys[r] = pool.gp[first]
				res.phys_hi[r] = pool.gp[g]
				break
			}
		} else if pool.fp_cross_call || !intervals[r].cross_call {
			for x in 0..pool.fp.len {
				if !is_taken(fp_taken, x * m, lo, hi) {
					take(&fp_taken, x * m, lo, hi)
					res.phys[r] = pool.fp[x]
					break
				}
			}
		}
	}
	return res
}

// has_in_range returns `true` if the sorted `xs` have a value from `lo` to `hi`, both included.
fn has_in_range(xs []int, lo int, hi int) bool {
	i := first_at_least(xs, lo)
	return i < xs.len && xs[i] <= hi
}

// first_at_least returns the index of the first of the sorted `xs` that is `x` or more.
fn first_at_least(xs []int, x int) int {
	lo := 0
	hi := xs.len
	for lo < hi {
		mid := (lo + hi) / 2
		if xs[mid] < x {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// first_after returns the first of the sorted `xs` greater than `x`, or `-1`.
fn first_after(xs []int, x int) int {
	i := first_at_least(xs, x + 1)
	return if i < xs.len { xs[i] } else { -1 }
}

fn is_taken(taken []bool, base int, lo int, hi int) bool {
	for i in lo..hi + 1 {
		if taken[base + i] {
			return true
		}
	}
	return false
}

fn take(taken &[]bool, base int, lo int, hi int) {
	for i in lo..hi + 1 {
		taken[base + i] = true
	}
}

// sort_by_weight sorts the registers `order` by their interval weight, the highest first. The sort is stable.
fn sort_by_weight(order &[]int, intervals []LiveInterval, al mem.Allocator) {
	tmp := []int{len: order.len, @allocator: al}
	for width := 1; width < order.len; width *= 2 {
		for lo := 0; lo < order.len; lo += 2 * width {
			mid := if lo + width < order.len { lo + width } else { order.len }
			hi := if lo + 2 * width < order.len { lo + 2 * width } else { order.len }
			i := lo
			j := mid
			k := lo
			for i < mid && j < hi {
				if intervals[order[j]].weight > intervals[order[i]].weight {
					tmp[k] = order[j]
					j++
				} else {
					tmp[k] = order[i]
					i++
				}
				k++
			}
			for i < mid {
				tmp[k] = order[i]
				i++
				k++
			}
			for j < hi {
				tmp[k] = order[j]
				j++
				k++
			}
		}
		for i in 0..order.len {
			order[i] = tmp[i]
		}
	}
	tmp.free()
}

// extend_interval extends `interval` to `pos` and adds `10` to the power of `depth` to its weight.
fn extend_interval(interval &LiveInterval, pos int, depth int) {
	if pos < interval.start {
		interval.start = pos
	}
	if pos > interval.end {
		interval.end = pos
	}
	weight := i64(1)
	for _ in 0..depth {
		weight *= 10
	}
	interval.weight += weight
}
