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
	match rt {
		types.Primitive {
			g.line(mut b, comptime_result_write('__w_ctr', rt.type))
		}
		types.String {
			g.line(mut b, 'fwrite(__w_ctr.str, 1, __w_ctr.len, __w_ctrf);')
		}
		types.FixedArray {
			elem := g.resolve_type(rt.value_type)
			if elem is types.Primitive {
				n := if rt.len < 0 { 0 } else { rt.len }
				write := comptime_result_write('__w_ctr.data[__w_ctri]', elem.type)
				g.line(mut b, 'for (int __w_ctri = 0; __w_ctri < ${n}; __w_ctri++) { ${write} fputc(0x0a, __w_ctrf); }')
			} else {
				g.line(mut b, '/* TODO comptime result element: ${elem.ident()} */')
			}
		}
		else {
			g.line(mut b, '/* TODO comptime result: ${rt.ident()} */')
		}
	}
	g.line(mut b, 'fclose(__w_ctrf);')
}

fn comptime_result_write(v string, t w.Type) string {
	if w.is_bool_kind(t) {
		return 'fputs(${v} ? "true" : "false", __w_ctrf);'
	}
	if w.is_float_kind(t) {
		return 'fprintf(__w_ctrf, "%.17g", (double)(${v}));'
	}
	if t.is_unsigned_integer() {
		return 'fprintf(__w_ctrf, "%llu", (unsigned long long)(${v}));'
	}
	return 'fprintf(__w_ctrf, "%lld", (long long)(${v}));'
}
