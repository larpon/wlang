// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.types

// agg_abi returns the System V classification of the aggregate type `t`.
fn (g &IRGen) agg_abi(t types.TypeId) AggAbi {
	size := g.size_of(t)
	abi := AggAbi{
		size:  size
		align: g.align_of(t)
	}
	if !g.hfa_into(t, &abi) || abi.hfa_n > 4 {
		abi.hfa = .none
		abi.hfa_n = 0
	}
	if size > 16 || size == 0 {
		abi.in_memory = true
		return abi
	}
	if !g.classify_into(t, 0, &abi) {
		abi.in_memory = true
		return abi
	}
	for i in 0..2 {
		if 8 * i < size && abi.classes[i] == .none {
			abi.classes[i] = .sse
		}
	}
	return abi
}

// classify_into merges the classes of the eightbytes of type `t` at byte offset `off` into `classes`.
// classify_into returns `false` if a field is not aligned.
fn (g &IRGen) classify_into(t types.TypeId, off int, classes &AggAbi) bool {
	ts := g.ts
	rt := g.base(t)
	if off % g.align_of(rt) != 0 {
		return false
	}
	if ts.is_ref(rt) {
		merge_class(classes, off, .integer)
		return true
	}
	rec := ts.get(rt)
	match rec.kind {
		.primitive {
			p := rec.data.prim.prim
			if p == .f32 || p == .f64 || p == .untyped_float {
				merge_class(classes, off, .sse)
			} else {
				merge_class(classes, off, .integer)
			}
		}
		.struct_type, .union_type, .string_type, .array, .map_type {
			fields := g.fields_of(rt)
			offs := g.field_offsets(rt)
			for i, fld in fields {
				if !g.classify_into(fld.tid, off + offs[i], classes) {
					return false
				}
			}
		}
		.fixed_array {
			et := rec.data.fa.value_type
			stride := g.stride_of(et)
			for i in 0..rec.data.fa.len {
				if !g.classify_into(et, off + i * stride, classes) {
					return false
				}
			}
		}
		.option, .result {
			return g.classify_into(rec.data.wrap.value_type, off, classes)
		}
		else {
			merge_class(classes, off, .integer)
		}
	}
	return true
}

// hfa_into counts the floats of the type `t` in `abi.hfa_n`.
// hfa_into returns `false` if `t` has another field or floats of another type than `abi.hfa`.
fn (g &IRGen) hfa_into(t types.TypeId, abi &AggAbi) bool {
	rt := g.base(t)
	if g.ts.is_ref(rt) {
		return false
	}
	rec := g.ts.get(rt)
	match rec.kind {
		.primitive {
			p := rec.data.prim.prim
			kind := if p == .f32 { ArgKind.f32 } else if p == .f64 { .f64 } else { .none }
			if kind == .none || (abi.hfa != .none && abi.hfa != kind) {
				return false
			}
			abi.hfa = kind
			abi.hfa_n++
			return true
		}
		.struct_type {
			for fld in g.fields_of(rt) {
				if !g.hfa_into(fld.tid, abi) {
					return false
				}
			}
			return abi.hfa_n > 0
		}
		.fixed_array {
			for _ in 0..rec.data.fa.len {
				if !g.hfa_into(rec.data.fa.value_type, abi) {
					return false
				}
			}
			return abi.hfa_n > 0
		}
		else {
			return false
		}
	}
}

fn merge_class(abi &AggAbi, off int, c EightClass) {
	i := off / 8
	if i > 1 {
		return
	}
	if abi.classes[i] == .integer || c == .integer {
		abi.classes[i] = .integer
	} else {
		abi.classes[i] = .sse
	}
}
