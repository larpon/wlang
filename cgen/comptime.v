// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import strings
import w
import w.ast
import w.types

fn (mut g Gen) gen_comptime_result(mut b strings.Builder, expr ast.ExprId) {
	cr := g.comptime_result or { return }
	s := g.gen_expr(expr)
	g.flush_pending(mut b)
	rt := g.resolve_type(cr.type)
	g.line(mut b, '${g.c_type(rt)} __w_ctr = ${s};')
	// Result file is passed as `argv[1]` to support reusable binaries...
	g.line(mut b, 'FILE* __w_ctrf = argc > 1 ? fopen(argv[1], "wb") : (FILE*)0;')
	g.line(mut b, 'if (!__w_ctrf) { return 1; }')
	g.gen_comptime_result_value(mut b, rt, '__w_ctr', 0)
	g.line(mut b, 'fclose(__w_ctrf);')
}

fn (mut g Gen) gen_comptime_result_value(mut b strings.Builder, t types.Type, v string, depth int) {
	rt := g.resolve_type(t)
	match rt {
		types.Primitive {
			g.line(mut b, '${comptime_result_write(v, rt.type)} fputc(0x0a, __w_ctrf);')
		}
		types.String {
			g.line(mut b, 'fprintf(__w_ctrf, "s%lld:", (long long)(${v}).len); fwrite((${v}).str, 1, (${v}).len, __w_ctrf); fputc(0x0a, __w_ctrf);')
		}
		types.FixedArray {
			n := if rt.len < 0 { 0 } else { rt.len }
			i := '__w_ctri${depth}'
			g.line(mut b, 'fprintf(__w_ctrf, "n%d", ${n}); fputc(0x0a, __w_ctrf);')
			g.line(mut b, 'for (int ${i} = 0; ${i} < ${n}; ${i}++) {')
			g.gen_comptime_result_value(mut b, rt.value_type, '${v}.data[${i}]', depth + 1)
			g.line(mut b, '}')
		}
		types.Struct {
			g.line(mut b, 'fprintf(__w_ctrf, "n%d", ${rt.fields.len}); fputc(0x0a, __w_ctrf);')
			for f in rt.fields {
				g.gen_comptime_result_value(mut b, f.type, '${v}.${c_field(f.ident)}',
					depth)
			}
		}
		else {
			g.line(mut b, '/* TODO comptime result: ${rt.ident()} */')
		}
	}
}

fn comptime_result_write(v string, t w.Type) string {
	if w.is_bool_kind(t) {
		return 'fputs(${v} ? "ptrue" : "pfalse", __w_ctrf);'
	}
	if w.is_float_kind(t) {
		return 'fprintf(__w_ctrf, "p%.17g", (double)(${v}));'
	}
	if t.is_unsigned_integer() {
		return 'fprintf(__w_ctrf, "p%llu", (unsigned long long)(${v}));'
	}
	return 'fprintf(__w_ctrf, "p%lld", (long long)(${v}));'
}
