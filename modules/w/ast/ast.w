// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.types

// W uses a "flat" AST approach in contrast to traditional tree-based ASTs.

pub alias ExprId = u32 // represents indicies in Ast.exprs
pub alias StmtId = u32 // represents indicies in Ast.stmts
pub alias FnDataId = u32 // represents indicies in Ast.fn_datas
pub alias SinterDataId = u32 // represents indicies in Ast.sinter_datas
pub alias StructDeclDataId = u32 // represents indicies in Ast.struct_decl_datas
pub alias EnumDeclDataId = u32 // represents indicies in Ast.enum_decl_datas

// Sentinel value for "no child" / absent optional
pub c_nothing :: u32(0)

pub enum AstType {
	program
	module
}

pub struct Ast {
	kind              AstType
	body              []StmtId
	errors            []w.WError
	expr_types        []types.TypeId // 0 = unknown
	scope_id          string
	// node "pools" - index 0 is reserved (sentinel)
	exprs             []Expr
	stmts             []Stmt
	// data "pools" of the `.fn_expr`/`.string_inter` exprs and `.struct_decl`/`.enum_decl` stmts, index 0 is reserved
	fn_datas          []FnExprData
	sinter_datas      []StringInterData
	struct_decl_datas []StructDeclData
	enum_decl_datas   []EnumDeclData

	comments          []Comment // In source order
	stmt_end_lines    #[StmtId]int // (`.fmt`) line of statement's last token
	arena             mem.Arena // for arrays and strings of nodes

	allocator         mem.Allocator
	base_allocator    mem.Allocator // for node pools, `arena` and `Ast`
}

// stmt_end_line returns the source line of the last token of statement `id`, or `default_line` if it is not known.
pub fn (a &Ast) stmt_end_line(id StmtId, default_line int) int {
	return a.stmt_end_lines[id] or { default_line }
}

// new_ast returns a heap allocated `Ast` with sentinel error nodes at index 0.
pub fn new_ast(allocator mem.Allocator) &Ast {
	a := &Ast{
		body:              []StmtId{cap: 32, @allocator: allocator}
		comments:          []Comment{@allocator: allocator}
		stmt_end_lines:    #[StmtId]int{@allocator: allocator}
		errors:            []w.WError{@allocator: allocator}
		exprs:             []Expr{cap: 128, @allocator: allocator}
		stmts:             []Stmt{cap: 64, @allocator: allocator}
		fn_datas:          []FnExprData{cap: 16, @allocator: allocator}
		sinter_datas:      []StringInterData{cap: 16, @allocator: allocator}
		struct_decl_datas: []StructDeclData{cap: 8, @allocator: allocator}
		enum_decl_datas:   []EnumDeclData{cap: 8, @allocator: allocator}
		arena:             mem.make_arena(cap: 65536, grow: true, allocator: allocator)
		base_allocator:    allocator
		@allocator:        allocator
	}
	a.allocator = a.arena.allocator()
	a.exprs << Expr{kind: .error_expr}
	a.stmts << Stmt{kind: .error_stmt}
	a.fn_datas << FnExprData{}
	a.sinter_datas << StringInterData{}
	a.struct_decl_datas << StructDeclData{}
	a.enum_decl_datas << EnumDeclData{}
	return a
}

// free frees `a`.
pub fn (a &Ast) free() {
	a.comments.free()
	a.stmt_end_lines.free()
	a.exprs.free()
	a.stmts.free()
	a.fn_datas.free()
	a.sinter_datas.free()
	a.struct_decl_datas.free()
	a.enum_decl_datas.free()
	a.body.free()
	a.errors.free()
	a.arena.free()
	al := a.base_allocator
	al.free(a)
}

// reserve_memory_for_tokens reserves memory for at least `token_count` tokens.
pub fn (a &Ast) reserve_memory_for_tokens(token_count int) {
	if token_count <= 0 {
		return
	}
	a.exprs.ensure_cap(token_count * 9 / 16)
	a.stmts.ensure_cap(token_count * 3 / 16)
}

@[inline]
pub fn (a &Ast) make_expr(e Expr) ExprId {
	a.exprs << e
	return ExprId(a.exprs.len - 1)
}

@[inline]
pub fn (a &Ast) make_stmt(s Stmt) StmtId {
	a.stmts << s
	return StmtId(a.stmts.len - 1)
}

@[inline]
pub fn (a &Ast) expr(id ExprId) Expr {
	$if !@d.no_bounds_checking {
		if int(id) >= int(a.exprs.len) {
			panic('Ast.expr: ExprId out of range')
		}
	}

	// return a.exprs[id]

	return *(&Expr(a.exprs.data + isize(id) * isize(a.exprs.elem_size)))
}

@[inline]
pub fn (a &Ast) stmt(id StmtId) Stmt {
	$if !@d.no_bounds_checking {
		if int(id) >= int(a.stmts.len) {
			panic('Ast.stmt: StmtId out of range')
		}
	}

	// return a.stmts[id]

	return *(&Stmt(a.stmts.data + isize(id) * isize(a.stmts.elem_size)))
}

// expr_kind returns the kind of expression `id` without copying the node.
@[inline]
pub fn (a &Ast) expr_kind(id ExprId) ExprKind {
	$if !@d.no_bounds_checking {
		if int(id) >= int(a.exprs.len) {
			panic('Ast.expr_kind: ExprId out of range')
		}
	}

	// return a.exprs[id].kind

	return (&Expr(a.exprs.data + isize(id) * isize(a.exprs.elem_size))).kind
}

// stmt_kind returns the kind of statement `id` without copying the node.
@[inline]
pub fn (a &Ast) stmt_kind(id StmtId) StmtKind {
	$if !@d.no_bounds_checking {
		if int(id) >= int(a.stmts.len) {
			panic('Ast.stmt_kind: StmtId out of range')
		}
	}

	// return a.stmts[id].kind

	return (&Stmt(a.stmts.data + isize(id) * isize(a.stmts.elem_size))).kind
}

// expr_ref returns a reference to expression `id` (NOTE: only valid until `a.exprs` grows!)
@[inline]
pub fn (a &Ast) expr_ref(id ExprId) &Expr {
	$if !@d.no_bounds_checking {
		if int(id) >= int(a.exprs.len) {
			panic('Ast.expr_ref: ExprId out of range')
		}
	}

	// return &a.exprs[id]

	return &Expr(a.exprs.data + isize(id) * isize(a.exprs.elem_size))
}

// stmt_ref returns a reference to statement `id` (NOTE: only valid until `a.stmts` grows!)
@[inline]
pub fn (a &Ast) stmt_ref(id StmtId) &Stmt {
	$if !@d.no_bounds_checking {
		if int(id) >= int(a.stmts.len) {
			panic('Ast.stmt_ref: StmtId out of range')
		}
	}

	// return &a.stmts[id]

	return &Stmt(a.stmts.data + isize(id) * isize(a.stmts.elem_size))
}

// fn_data returns a reference to the data of `.fn_expr` `e`.
@[inline]
pub fn (a &Ast) fn_data(e Expr) &FnExprData {
	$if !@d.no_bounds_checking {
		if e.kind != .fn_expr || e.data.fn == c_nothing || e.data.fn >= a.fn_datas.len {
			panic('Ast.fn_data: not a fn expression of this tree')
		}
	}
	return &a.fn_datas[e.data.fn]
}

// sinter_data returns a reference to the data of `.string_inter` `e`.
@[inline]
pub fn (a &Ast) sinter_data(e Expr) &StringInterData {
	$if !@d.no_bounds_checking {
		if e.kind != .string_inter || e.data.sinter == c_nothing || e.data.sinter >= a.sinter_datas.len {
			panic('Ast.sinter_data: not a string interpolation of this tree')
		}
	}
	return &a.sinter_datas[e.data.sinter]
}

// struct_decl_data returns a reference to the data of `.struct_decl` `s`.
@[inline]
pub fn (a &Ast) struct_decl_data(s Stmt) &StructDeclData {
	$if !@d.no_bounds_checking {
		if s.kind != .struct_decl || s.data.struct_decl == c_nothing || s.data.struct_decl >= a.struct_decl_datas.len {
			panic('Ast.struct_decl_data: not a struct declaration of this tree')
		}
	}
	return &a.struct_decl_datas[s.data.struct_decl]
}

// enum_decl_data returns a reference to the data of `.enum_decl` `s`.
@[inline]
pub fn (a &Ast) enum_decl_data(s Stmt) &EnumDeclData {
	$if !@d.no_bounds_checking {
		if s.kind != .enum_decl || s.data.enum_decl == c_nothing || s.data.enum_decl >= a.enum_decl_datas.len {
			panic('Ast.enum_decl_data: not an enum declaration of this tree')
		}
	}
	return &a.enum_decl_datas[s.data.enum_decl]
}

// add_fn_data adds the fn data `d` and returns its id.
@[inline]
pub fn (a &Ast) add_fn_data(d FnExprData) FnDataId {
	a.fn_datas << d
	return FnDataId(a.fn_datas.len - 1)
}

// add_sinter_data adds the string interpolation data `d` and returns its id.
@[inline]
pub fn (a &Ast) add_sinter_data(d StringInterData) SinterDataId {
	a.sinter_datas << d
	return SinterDataId(a.sinter_datas.len - 1)
}

// add_struct_decl_data adds the struct declaration data `d` and returns its id.
@[inline]
pub fn (a &Ast) add_struct_decl_data(d StructDeclData) StructDeclDataId {
	a.struct_decl_datas << d
	return StructDeclDataId(a.struct_decl_datas.len - 1)
}

// add_enum_decl_data adds the enum declaration data `d` and returns its id.
@[inline]
pub fn (a &Ast) add_enum_decl_data(d EnumDeclData) EnumDeclDataId {
	a.enum_decl_datas << d
	return EnumDeclDataId(a.enum_decl_datas.len - 1)
}

@[inline]
pub fn (a &Ast) set_expr(id ExprId, e Expr) {
	$if !@d.no_bounds_checking {
		if id <= 0 || id >= a.exprs.len {
			panic('Ast.set_expr: ExprId out of range')
		}
	}
	a.exprs[id] = e
}

@[inline]
pub fn (a &Ast) set_stmt(id StmtId, s Stmt) {
	$if !@d.no_bounds_checking {
		if id <= 0 || id >= a.stmts.len {
			panic('Ast.set_stmt: StmtId out of range')
		}
	}
	a.stmts[id] = s
}

// move_expr moves expression `from` to `to` (`from` is replaced with a `nil` literal).
pub fn (a &Ast) move_expr(from ExprId, to ExprId) {
	a.set_expr(to, a.expr(from))
	a.set_nil(from)
}

// move_comptime_if_value moves value `from` of taken branch to compile time `$if` expression `to` + deletes the `if`.
pub fn (a &Ast) move_comptime_if_value(from ExprId, to ExprId) {
	if_id := a.expr(to).data.ct.left
	a.move_expr(from, to)
	a.delete_expr(if_id)
}

// delete_comptime_if deletes all of compile time `if` expression `id` *except* branch `taken`.
pub fn (a &Ast) delete_comptime_if(id ExprId, taken StmtId) {
	if_data := a.expr(id).data.if
	a.delete_expr(if_data.cond)
	if if_data.body != taken {
		a.delete_stmt(if_data.body)
	}
	for _, elseif in if_data.elseif {
		a.delete_expr(elseif.cond)
		if elseif.body != taken {
			a.delete_stmt(elseif.body)
		}
	}
	if if_data.else_id != taken {
		a.delete_stmt(if_data.else_id)
	}
}

// set_nil replaces expression `id` with a `nil` literal.
pub fn (a &Ast) set_nil(id ExprId) {
	a.set_expr(id, Expr{kind: .nil_lit, pos: a.expr(id).pos})
}

pub enum MarkKind {
	deleted
	context_init_end // NOTE: NO-OP used to mark the end of the implicit `context`, used for easier testing of byte code
	builtin_end // NOTE: NO-OP marking the end of injected builtin/module declarations, used for easier testing of byte code
}

// MarkData is used for various(?) marks in the AST...
pub struct MarkData {
	mark_kind MarkKind
}

// StmtMarkData is used for various(?) marks in the AST...
pub struct StmtMarkData {
	mark_kind MarkKind
}

// delete_expr replaces `exprs` slot `id` (and any children) with `MarkExpr{kind: .deleted}` / `MarkStmt{kind: .deleted}` nodes.
pub fn (a &Ast) delete_expr(id ExprId) {
	if id == c_nothing {
		return
	}
	expr := a.expr(id)
	match expr.kind {
		.error_expr, .nil_lit, .basic_lit, .ident, .context_expr, .enum_value, .comptime_const, .mark {}
		.string_inter {
			for _, eid in a.sinter_data(expr).exprs {
				a.delete_expr(eid)
			}
			a.delete_expr(a.sinter_data(expr).at_expr)
		}
		.struct_init {
			for _, kv in expr.data.struct_ini.kvs {
				a.delete_expr(kv.key)
				a.delete_expr(kv.value)
			}
		}
		.array_init {
			for _, eid in expr.data.array_ini.exprs {
				a.delete_expr(eid)
			}
		}
		.map_init {
			for _, kv in expr.data.map_ini.kvs {
				a.delete_expr(kv.key)
				a.delete_expr(kv.value)
			}
			a.delete_expr(expr.data.map_ini.alloc_id)
		}
		.infix, .assign {
			a.delete_expr(expr.data.infix.left)
			a.delete_expr(expr.data.infix.right)
		}
		.prefix {
			a.delete_expr(expr.data.prefix.right)
		}
		.call {
			a.delete_expr(expr.data.call.left)
			for _, arg_id in expr.data.call.exprs {
				a.delete_expr(arg_id)
			}
			a.delete_stmt(expr.data.call.or_block)
		}
		.index {
			a.delete_expr(expr.data.index.left)
			a.delete_expr(expr.data.index.right)
			a.delete_stmt(expr.data.index.or_block)
		}
		.member {
			a.delete_expr(expr.data.ident.left)
			a.delete_expr(expr.data.ident.dyn_ident)
		}
		.group, .cast_expr {
			a.delete_expr(expr.data.group.left)
		}
		.comptime_expr {
			a.delete_expr(expr.data.ct.left)
		}
		.fn_expr {
			a.delete_stmt(a.fn_data(expr).body)
			a.delete_stmt(a.fn_data(expr).modify_body)
		}
		.if_expr {
			a.delete_expr(expr.data.if.match_expr)
			a.delete_expr(expr.data.if.cond)
			a.delete_stmt(expr.data.if.body)
			for _, elif in expr.data.if.elseif {
				for _, sid in elif.prelude {
					a.delete_stmt(sid)
				}
				a.delete_expr(elif.cond)
				a.delete_stmt(elif.body)
			}
			a.delete_stmt(expr.data.if.else_id)
		}
		.chan_expr {
			a.delete_expr(expr.data.chan.cap_id)
			a.delete_expr(expr.data.chan.left)
			a.delete_expr(expr.data.chan.right)
			a.delete_stmt(expr.data.chan.or_block)
			for _, b in expr.data.chan.branches {
				a.delete_expr(b.left)
				a.delete_expr(b.expr)
				a.delete_stmt(b.body)
			}
		}
	}
	a.set_expr(id, Expr{
		kind: .mark
		pos:  expr.pos
		data: ExprData{
			mark: MarkData{mark_kind: .deleted}
		}
	})
}

// delete_stmt replaces `stmts` slot `id` (and any children) with `MarkExpr{kind: .deleted}` / `MarkStmt{kind: .deleted}` nodes.
pub fn (a &Ast) delete_stmt(id StmtId) {
	if id == c_nothing {
		return
	}
	stmt := a.stmt(id)
	match stmt.kind {
		.error_stmt, .break_stmt, .continue_stmt, .semicolon, .alias_decl, .c_block, .import_stmt, .mark {}
		.assert_stmt {
			a.delete_expr(stmt.data.es.expr)
			a.delete_expr(stmt.data.es.message)
		}
		.print_stmt {
			a.delete_expr(stmt.data.print.expr)
		}
		.expr_stmt, .return_stmt {
			a.delete_expr(stmt.data.es.expr)
		}
		.block {
			for _, child_id in stmt.data.block.body {
				a.delete_stmt(child_id)
			}
		}
		.decl {
			a.delete_expr(stmt.data.decl.value)
		}
		.for_stmt {
			a.delete_stmt(stmt.data.for.init)
			for _, sid in stmt.data.for.prelude {
				a.delete_stmt(sid)
			}
			a.delete_expr(stmt.data.for.cond)
			a.delete_expr(stmt.data.for.incr)
			a.delete_stmt(stmt.data.for.stmt_body)
		}
		.struct_decl {
			for _, field in a.struct_decl_data(stmt).struct_fields {
				a.delete_expr(field.default_id)
			}
		}
		.enum_decl {
			for _, field in a.enum_decl_data(stmt).enum_fields {
				a.delete_expr(field.value_id)
			}
		}
		.comptime_stmt {
			a.delete_stmt(stmt.data.ct.stmt_body)
		}
		.context_push, .defer_stmt {
			a.delete_stmt(stmt.data.defer.stmt_body)
		}
	}
	a.set_stmt(id, Stmt{
		kind: .mark
		pos:  stmt.pos
		data: StmtData{
			mark: StmtMarkData{mark_kind: .deleted}
		}
	})
}

pub fn (a &Ast) error_at(msg string, pos w.Pos) {
	a.errors << w.WError{area: .ast, text: msg, pos: pos}
}

// module_ident returns the module name of a module tree, '' for the program and the builtin module.
pub fn (a &Ast) module_ident() string {
	dot := a.scope_id.last_index('.') or { -1 }
	if a.kind != .module || dot < 0 {
		return ''
	}
	return w.str_view(a.scope_id, dot + 1, int(a.scope_id.len))
}

// has_errors returns `true` if AST has any errors.
@[inline]
pub fn (a &Ast) has_errors() bool {
	return a.errors.len > 0
}

// merge merges `other` `AST` into this `AST`.
// merge returns the offset-adjusted body `StmtId`.
pub fn (a &Ast) merge(other &Ast) []StmtId {
	body := []StmtId{cap: other.body.len, @allocator: a.allocator}
	for _, id in other.body {
		body << a.copy_stmt_from(other, id)
	}
	return body
}

// copy_expr_arr deep-copies each ExprId in `ids` into fresh nodes.
fn (a &Ast) copy_expr_arr_from(src &Ast, ids []ExprId) []ExprId {
	out := []ExprId{cap: ids.len, @allocator: a.allocator}
	for _, id in ids {
		out << a.copy_expr_from(src, id)
	}
	return out
}

// copy_stmt_arr deep-copies each StmtId in `ids` into fresh nodes.
fn (a &Ast) copy_stmt_arr_from(src &Ast, ids []StmtId) []StmtId {
	out := []StmtId{cap: ids.len, @allocator: a.allocator}
	for _, id in ids {
		out << a.copy_stmt_from(src, id)
	}
	return out
}

// copy_kvs deep-copies key/value pairs.
fn (a &Ast) copy_kvs_from(src &Ast, kvs []KeyValue) []KeyValue {
	out := []KeyValue{cap: kvs.len, @allocator: a.allocator}
	for _, kv in kvs {
		out << KeyValue{
			key:   a.copy_expr_from(src, kv.key)
			value: a.copy_expr_from(src, kv.value)
		}
	}
	return out
}

// copy_elseifs deep-copies match/if else-if arms (cond + body + prelude).
fn (a &Ast) copy_elseifs_from(src &Ast, arms []ElseIf) []ElseIf {
	out := []ElseIf{cap: arms.len, @allocator: a.allocator}
	for _, el in arms {
		out << ElseIf{
			pos:     el.pos
			cond:    a.copy_expr_from(src, el.cond)
			body:    a.copy_stmt_from(src, el.body)
			prelude: a.copy_stmt_arr_from(src, el.prelude)
		}
	}
	return out
}

// copy_attrs remaps each attribute's `value` ExprId (a `@[attr: <expr>]` argument).
fn (a &Ast) copy_attrs_from(src &Ast, attrs [4]Attribute) [4]Attribute {
	out := attrs
	for i := 0; i < 4; i = i + 1 {
		out[i] = Attribute{
			ident: attrs[i].ident
			value: a.copy_expr_from(src, attrs[i].value)
		}
	}
	return out
}

// copy_fields deep-copies struct fields (remapping each `default_id` + attribute exprs).
fn (a &Ast) copy_fields_from(src &Ast, fields []StructField) []StructField {
	out := []StructField{cap: fields.len, @allocator: a.allocator}
	for _, f in fields {
		out << StructField{
			pos:        f.pos
			ident:      f.ident
			tid:        f.tid
			default_id: a.copy_expr_from(src, f.default_id)
			attributes: a.copy_attrs_from(src, f.attributes)
		}
	}
	return out
}

// copy_enum_fields deep-copies enum fields (remapping each `value_id`).
fn (a &Ast) copy_enum_fields_from(src &Ast, fields []EnumFieldDecl) []EnumFieldDecl {
	out := []EnumFieldDecl{cap: fields.len, @allocator: a.allocator}
	for _, f in fields {
		out << EnumFieldDecl{
			pos:      f.pos
			ident:    f.ident
			value_id: a.copy_expr_from(src, f.value_id)
		}
	}
	return out
}

// copy_expr_from copies expr (+ children) from `src_id` in `src` into `a`.
pub fn (a &Ast) copy_expr_from(src &Ast, src_id ExprId) ExprId {
	if src_id == c_nothing {
		return c_nothing
	}
	e := src.expr(src_id)
	ne := Expr{
		kind:    e.kind
		pos:     e.pos
		is_none: e.is_none
		data:    e.data
	}
	match e.kind {
		.error_expr, .nil_lit, .basic_lit, .comptime_const, .context_expr, .mark {
			// no child ids
		}
		.string_inter {
			d := *src.sinter_data(e)
			d.at_expr = a.copy_expr_from(src, d.at_expr)
			d.exprs = a.copy_expr_arr_from(src, d.exprs)
			d.strs = d.strs.clone(a.allocator)
			d.raws = d.raws.clone(a.allocator)
			d.fmts = d.fmts.clone(a.allocator)
			if src != a {
				a.own_sinter_strings(&d)
			}
			ne.data.sinter = a.add_sinter_data(d)
		}
		.struct_init {
			ne.data.struct_ini.kvs = a.copy_kvs_from(src, e.data.struct_ini.kvs)
			ne.data.struct_ini.poly_args = e.data.struct_ini.poly_args.clone(a.allocator)
		}
		.array_init {
			ne.data.array_ini.init_id = a.copy_expr_from(src, e.data.array_ini.init_id)
			ne.data.array_ini.cap_id = a.copy_expr_from(src, e.data.array_ini.cap_id)
			ne.data.array_ini.len_id = a.copy_expr_from(src, e.data.array_ini.len_id)
			ne.data.array_ini.alloc_id = a.copy_expr_from(src, e.data.array_ini.alloc_id)
			ne.data.array_ini.exprs = a.copy_expr_arr_from(src, e.data.array_ini.exprs)
		}
		.map_init {
			ne.data.map_ini.alloc_id = a.copy_expr_from(src, e.data.map_ini.alloc_id)
			ne.data.map_ini.kvs = a.copy_kvs_from(src, e.data.map_ini.kvs)
		}
		.ident, .member, .enum_value {
			ne.data.ident.left = a.copy_expr_from(src, e.data.ident.left)
			ne.data.ident.dyn_ident = a.copy_expr_from(src, e.data.ident.dyn_ident)
		}
		.infix, .assign {
			ne.data.infix.left = a.copy_expr_from(src, e.data.infix.left)
			ne.data.infix.right = a.copy_expr_from(src, e.data.infix.right)
		}
		.prefix {
			ne.data.prefix.right = a.copy_expr_from(src, e.data.prefix.right)
		}
		.fn_expr {
			d := *src.fn_data(e)
			d.body = a.copy_stmt_from(src, d.body)
			d.modify_body = a.copy_stmt_from(src, d.modify_body)
			d.params = d.params.clone(a.allocator)
			d.captures = d.captures.clone(a.allocator)
			d.poly_params = d.poly_params.clone(a.allocator)
			d.attributes = a.copy_attrs_from(src, d.attributes)
			if src != a {
				a.own_fn_strings(&d)
			}
			ne.data.fn = a.add_fn_data(d)
		}
		.chan_expr {
			ne.data.chan.cap_id = a.copy_expr_from(src, e.data.chan.cap_id)
			ne.data.chan.left = a.copy_expr_from(src, e.data.chan.left)
			ne.data.chan.right = a.copy_expr_from(src, e.data.chan.right)
			ne.data.chan.or_block = a.copy_stmt_from(src, e.data.chan.or_block)
			branches := []SelectBranch{cap: e.data.chan.branches.len, @allocator: a.allocator}
			for _, b in e.data.chan.branches {
				branches << SelectBranch{
					pos:   b.pos
					kind:  b.kind
					ident: b.ident
					left:  a.copy_expr_from(src, b.left)
					expr:  a.copy_expr_from(src, b.expr)
					body:  a.copy_stmt_from(src, b.body)
				}
			}
			ne.data.chan.branches = branches
		}
		.call {
			ne.data.call.left = a.copy_expr_from(src, e.data.call.left)
			ne.data.call.or_block = a.copy_stmt_from(src, e.data.call.or_block)
			ne.data.call.exprs = a.copy_expr_arr_from(src, e.data.call.exprs)
			ne.data.call.poly_args = e.data.call.poly_args.clone(a.allocator)
			ne.data.call.is_args_rewritten = false
			// NOTE: the CAT injects a method call's receiver as `exprs[0]` (`is_receiver_injected`)
			// and the backends read the receiver by comparing it with the callee's left side,
			// so the copy keeps them the SAME node instead of two copies of it
			old_callee := src.expr(e.data.call.left)
			if e.data.call.is_receiver_injected && old_callee.kind == .member && e.data.call.exprs.len > 0
				&& e.data.call.exprs[0] == old_callee.data.ident.left {
				ne.data.call.exprs[0] = a.expr(ne.data.call.left).data.ident.left
			}
		}
		.index {
			ne.data.index.left = a.copy_expr_from(src, e.data.index.left)
			ne.data.index.right = a.copy_expr_from(src, e.data.index.right)
			ne.data.index.or_block = a.copy_stmt_from(src, e.data.index.or_block)
		}
		.group, .cast_expr {
			ne.data.group.left = a.copy_expr_from(src, e.data.group.left)
		}
		.comptime_expr {
			ne.data.ct.left = a.copy_expr_from(src, e.data.ct.left)
			ne.data.ct.poly_args = e.data.ct.poly_args.clone(a.allocator)
		}
		.if_expr {
			ne.data.if.match_expr = a.copy_expr_from(src, e.data.if.match_expr)
			ne.data.if.cond = a.copy_expr_from(src, e.data.if.cond)
			ne.data.if.body = a.copy_stmt_from(src, e.data.if.body)
			ne.data.if.else_id = a.copy_stmt_from(src, e.data.if.else_id)
			ne.data.if.elseif = a.copy_elseifs_from(src, e.data.if.elseif)
		}
	}
	if src != a {
		a.own_expr_strings(&ne)
	}
	return a.make_expr(ne)
}

// copy_stmt_from copies stmt (+ children) from `src_id` in `src` into `a`.
pub fn (a &Ast) copy_stmt_from(src &Ast, src_id StmtId) StmtId {
	if src_id == c_nothing {
		return c_nothing
	}
	s := src.stmt(src_id)
	ns := Stmt{
		kind: s.kind
		pos:  s.pos
		data: s.data
	}
	match s.kind {
		.error_stmt, .break_stmt, .continue_stmt, .semicolon, .alias_decl, .import_stmt, .mark {
			// no child ids
		}
		.c_block {
			ns.data.cblock.lines = s.data.cblock.lines.clone(a.allocator)
		}
		.assert_stmt, .expr_stmt, .return_stmt {
			ns.data.es.expr = a.copy_expr_from(src, s.data.es.expr)
			ns.data.es.message = a.copy_expr_from(src, s.data.es.message)
		}
		.print_stmt {
			ns.data.print.expr = a.copy_expr_from(src, s.data.print.expr)
		}
		.block {
			ns.data.block.body = a.copy_stmt_arr_from(src, s.data.block.body)
		}
		.decl {
			ns.data.decl.value = a.copy_expr_from(src, s.data.decl.value)
		}
		.for_stmt {
			ns.data.for.init = a.copy_stmt_from(src, s.data.for.init)
			ns.data.for.cond = a.copy_expr_from(src, s.data.for.cond)
			ns.data.for.incr = a.copy_expr_from(src, s.data.for.incr)
			ns.data.for.stmt_body = a.copy_stmt_from(src, s.data.for.stmt_body)
			ns.data.for.prelude = a.copy_stmt_arr_from(src, s.data.for.prelude)
		}
		.struct_decl {
			d := *src.struct_decl_data(s)
			d.struct_fields = a.copy_fields_from(src, d.struct_fields)
			d.attributes = a.copy_attrs_from(src, d.attributes)
			d.poly_params = d.poly_params.clone(a.allocator)
			if src != a {
				a.own_struct_decl_strings(&d)
			}
			ns.data.struct_decl = a.add_struct_decl_data(d)
		}
		.enum_decl {
			d := *src.enum_decl_data(s)
			d.enum_fields = a.copy_enum_fields_from(src, d.enum_fields)
			d.poly_params = d.poly_params.clone(a.allocator)
			d.attributes = a.copy_attrs_from(src, d.attributes)
			if src != a {
				a.own_enum_decl_strings(&d)
			}
			ns.data.enum_decl = a.add_enum_decl_data(d)
		}
		.comptime_stmt {
			ns.data.ct.stmt_body = a.copy_stmt_from(src, s.data.ct.stmt_body)
		}
		.context_push, .defer_stmt {
			ns.data.defer.stmt_body = a.copy_stmt_from(src, s.data.defer.stmt_body)
		}
	}
	if src != a {
		a.own_stmt_strings(&ns)
	}
	return a.make_stmt(ns)
}

// copy_expr deep-copies expr `id` within this tree.
@[inline]
pub fn (a &Ast) copy_expr(id ExprId) ExprId {
	return a.copy_expr_from(a, id)
}

// copy_stmt deep-copies stmt `id` within this tree.
@[inline]
pub fn (a &Ast) copy_stmt(id StmtId) StmtId {
	return a.copy_stmt_from(a, id)
}

$load './clone.w'
$load './expr.w'
$load './stmt.w'
$load './fmt.w'
$load './fmt_cast.w'
$load './walk.w'
$if @d.dump_ast || @d.dump_program {
	$load './dump.w'
}

// collect_idents_in_expr appends the id of every `.ident` expression of `id` (+ children) to `out`.
pub fn (a &Ast) collect_idents_in_expr(id ExprId, out []ExprId) {
	if id == c_nothing {
		return
	}
	if a.expr(id).kind == .ident {
		out << id
	}
	children := a.child_exprs(id, context.@allocator)
	for _, child in children {
		a.collect_idents_in_expr(child, out)
	}
	children.free()
	stmts := a.child_stmts(id, context.@allocator)
	for _, sid in stmts {
		a.collect_idents_in_stmt(sid, out)
	}
	stmts.free()
}

// collect_idents_in_stmt appends the id of every `.ident` expression of `id` (+ children) to `out`.
pub fn (a &Ast) collect_idents_in_stmt(id StmtId, out []ExprId) {
	if id == c_nothing {
		return
	}
	exprs := a.stmt_exprs(id, context.@allocator)
	for _, eid in exprs {
		a.collect_idents_in_expr(eid, out)
	}
	exprs.free()
	stmts := a.stmt_stmts(id, context.@allocator)
	for _, sid in stmts {
		a.collect_idents_in_stmt(sid, out)
	}
	stmts.free()
}

pub fn is_simple_init_expr(code_ast &Ast, id ExprId) bool {
	e := code_ast.expr(id)
	return match e.kind {
		.nil_lit, .basic_lit, .enum_value, .comptime_const {
			true
		}
		.cast_expr {
			is_simple_init_expr(code_ast, e.data.group.left)
		}
		.group {
			is_simple_init_expr(code_ast, e.data.group.left)
		}
		.prefix {
			is_simple_init_expr(code_ast, e.data.prefix.right)
		}
		.infix {
			is_simple_init_expr(code_ast, e.data.infix.left) && is_simple_init_expr(code_ast, e.data.infix.right)
		}
		else {
			false
		}
	}
}

// is_module_init_stmt returns `true` if module statement `id` is a desugared global initializer
// (`tab :: [1, 2]` -> `__new_array` + `__push` calls), not e.g. the idents of a stray `module mod` line.
pub fn is_module_init_stmt(code_ast &Ast, id StmtId) bool {
	stmt := code_ast.stmt(id)
	if stmt.kind != .expr_stmt {
		return false
	}
	e := code_ast.expr(stmt.data.es.expr)
	return e.kind == .call || e.kind == .assign
}

// expr_type returns type id of expression `id`, or 0 if not known.
@[inline]
pub fn (a &Ast) expr_type(id ExprId) types.TypeId {
	if int(id) < int(a.expr_types.len) {
		return a.expr_types[int(id)]
	}
	return 0
}
