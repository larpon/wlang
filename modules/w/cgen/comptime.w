// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w.ast
$import w.types

// gen_comptime_result writes the C code storing value of `$run` result `expr` to file `argv[1]`. A primitive is
// `p<integer>` (a float its IEEE bits as `f64`), a string `s<len>:<bytes>`, a struct or fixed-size array `n<count>`
// followed by its items, all ending with a newline.
fn (g &Gen) gen_comptime_result(b &strings.Builder, expr ast.ExprId) {
	cr := g.comptime_result
	if cr.type == 0 {
		return
	}
	s := g.gen_expr(expr)
	g.flush_pending(b)
	rt := g.resolve_type(cr.type)
	g.line(b, '${g.c_type(rt)} __w_ctr = ${s};')
	g.line(b, 'FILE* __w_ctrf = argc > 1 ? fopen(argv[1], "wb") : (FILE*)0;')
	g.line(b, 'if (!__w_ctrf) { return 1; }')
	g.gen_comptime_result_value(b, rt, '__w_ctr', 0)
	g.line(b, 'fclose(__w_ctrf);')
}

fn (g &Gen) gen_comptime_result_value(b &strings.Builder, t types.TypeId, v string, depth int) {
	ts := g.types_reg
	al := g.allocator
	rt := g.resolve_type(t)
	rec := ts.get(rt)
	match rec.kind {
		.primitive {
			g.line(b, '${comptime_result_write(v, rec.data.prim.prim)} fputc(0x0a, __w_ctrf);'@(al))
		}
		.rune_type {
			g.line(b, '${comptime_result_write(v, .u32)} fputc(0x0a, __w_ctrf);'@(al))
		}
		.string_type {
			g.line(b, 'fprintf(__w_ctrf, "s%lld:", (long long)(${v}).len); fwrite((${v}).str, 1, (${v}).len, __w_ctrf); fputc(0x0a, __w_ctrf);'@(al))
		}
		.fixed_array {
			n := if rec.data.fa.len < 0 { 0 } else { rec.data.fa.len }
			i := '__w_ctri${depth}'@(al)
			g.line(b, 'fprintf(__w_ctrf, "n%d", ${n}); fputc(0x0a, __w_ctrf);'@(al))
			g.line(b, 'for (int ${i} = 0; ${i} < ${n}; ${i}++) {'@(al))
			g.gen_comptime_result_value(b, rec.data.fa.value_type, '${v}.data[${i}]'@(al), depth + 1)
			g.line(b, '}')
		}
		.struct_type {
			g.line(b, 'fprintf(__w_ctrf, "n%d", ${rec.data.st.fields.len}); fputc(0x0a, __w_ctrf);'@(al))
			for _, f in rec.data.st.fields {
				g.gen_comptime_result_value(b, f.tid, '${v}.${c_field(f.ident, al)}'@(al), depth)
			}
		}
		else {
			panic('(${@code.file}:${@code.line}) unexpected `\$run` result type "${ts.ident(rt)}"')
		}
	}
}

fn comptime_result_write(v string, t types.Prim) string {
	if t == .bool || t == .untyped_bool {
		return 'fputs(${v} ? "p1" : "p0", __w_ctrf);'
	}
	if types.prim_is_float_kind(t) {
		return '{ double __w_ctrd = (double)(${v}); unsigned long long __w_ctrb; memcpy(&__w_ctrb, &__w_ctrd, 8); fprintf(__w_ctrf, "p%llu", __w_ctrb); }'
	}
	if types.prim_is_unsigned_integer(t) {
		return 'fprintf(__w_ctrf, "p%llu", (unsigned long long)(${v}));'
	}
	return 'fprintf(__w_ctrf, "p%lld", (long long)(${v}));'
}
