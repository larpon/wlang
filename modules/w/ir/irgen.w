// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.cgen
$import w.facts
$import w.target
$import w.types

struct Local {
	slot    int = -1
	tid     types.TypeId
	by_ref  bool
	env_off int = -1
}

struct Loop {
	label      string
	break_l    int
	continue_l int
}

struct FnEntry {
	key       string
	ai        int
	fe        ast.ExprId
	func      &Func = nil
	is_extern bool
	addr      u64
}

struct Val {
	reg         int = -1
	tid         types.TypeId
	is_addr     bool
	stores_addr bool // `dst` of `branch_body`, see `if_ref`
}

struct ScalarInfo {
	class  RegClass
	size   int
	signed bool
}

// IRGen generates the IR fns of a (checked) program AST.
pub struct IRGen {
	resolver       &cgen.Gen = nil // name and type resolution of `cgen`
	facts          &facts.Facts = nil
	ts             &types.Types = nil
	layout         target.DataLayout
	al             mem.Allocator // allocator of the compiler
	rt_al          mem.Allocator // allocator of the program memory
	fns            []FnEntry
	fn_index       #[string]int
	worklist       []int
	data           []u8
	string_offsets #[string]int // string literal -> offset of bytes in `data`
	globals_size   int
	global_offsets #[string]int // global C name -> offset in the globals
	global_types   #[string]types.TypeId
	field_offs     #[int][]int // struct type -> offsets of fields
	externs        #[string]u64
	lib_handles    #[string]&void // libraries that `resolve_extern` opened
	foreign_vars   #[string]ForeignVar
	capture_types  #[string]#[string]types.TypeId // closure fn key -> types of captured variables
	missing_syms   #[string]string // C symbol that is not found -> error
	errors         []string
	// fn the IR is generated for
	f              &Func = nil
	scopes         []#[string]Local
	loops          []Loop
	cur_ret        types.TypeId
	ctx_slot       int // slot with `context` pointer
	owns_ctx       bool
	ierror_tid     types.TypeId
	context_tid    types.TypeId
	is_comptime    bool
	comptime_tid   types.TypeId
	comptime_off   int
	// backend that the IR is for
	backend        string // name of backend in errors
	resolve_extern ExternResolver = nil
	make_stub      StubMaker = nil
	free_stub      StubFreer = nil
	shim_prefix    string // W fn `<shim_prefix><s>` implements C fn `s` if it exists, see `shim`
	can_spawn      bool = true
	can_callback   bool = true // `true` if C can call a W function
	can_call_c_ptr bool = true // `true` if W can call a `@[c_abi]` C function pointer (no `context`)
}

pub fn new_irgen(code_ast &ast.Ast, code_facts &facts.Facts, al mem.Allocator) &IRGen {
	alloc :: __pick_allocator(al, context.@allocator)
	resolver := cgen.new_gen(code_ast, code_facts, alloc)
	resolver.prepare()
	g := &IRGen{
		resolver:       resolver
		facts:          code_facts
		ts:             code_facts.types_reg
		layout:         code_facts.data_layout()
		al:             alloc
		fns:            []FnEntry{@allocator: alloc}
		fn_index:       #[string]int{@allocator: alloc}
		worklist:       []int{@allocator: alloc}
		data:           []u8{cap: 4096, @allocator: alloc}
		string_offsets: #[string]int{@allocator: alloc}
		global_offsets: #[string]int{@allocator: alloc}
		global_types:   #[string]types.TypeId{@allocator: alloc}
		field_offs:     #[int][]int{@allocator: alloc}
		externs:        #[string]u64{@allocator: alloc}
		lib_handles:    #[string]&void{@allocator: alloc}
		foreign_vars:   #[string]ForeignVar{@allocator: alloc}
		capture_types:  #[string]#[string]types.TypeId{@allocator: alloc}
		missing_syms:   #[string]string{@allocator: alloc}
		errors:         []string{@allocator: alloc}
		scopes:         []#[string]Local{@allocator: alloc}
		loops:          []Loop{@allocator: alloc}
		@allocator:     alloc
	}
	g.ierror_tid = g.resolver.resolve_type(code_facts.find_type(w.c_builtin_ierror_ident, w.c_global_ident))
	g.context_tid = g.resolver.resolve_type(code_facts.find_type(w.c_builtin_context_ident, w.c_global_ident))
	// data starts after offset `0`. `0` means "no address"
	g.data << u8(0)
	return g
}

fn (g &IRGen) error(msg string) {
	if msg !in g.errors {
		g.errors << msg
	}
}

fn (g &IRGen) a() &ast.Ast {
	return g.resolver.a
}

//
// types
//

fn (g &IRGen) base(t types.TypeId) types.TypeId {
	return g.resolver.unalias_type(g.resolver.resolve_type(t))
}

// size_of returns the size of `t`, `0` for an unknown type of an expression with an error.
pub fn (g &IRGen) size_of(t types.TypeId) int {
	if t <= 0 || g.ts.is_unknown(g.base(t)) {
		return 0
	}
	return g.layout.size_of(g.ts, g.base(t))
}

fn (g &IRGen) align_of(t types.TypeId) int {
	if t <= 0 || g.ts.is_unknown(g.base(t)) {
		return 1
	}
	a := g.layout.align_of(g.ts, g.base(t))
	return if a < 1 { 1 } else { a }
}

fn (g &IRGen) stride_of(t types.TypeId) int {
	return align_up(g.size_of(t), g.align_of(t))
}

fn (g &IRGen) is_aggregate(t types.TypeId) bool {
	rt := g.base(t)
	if g.ts.is_ref(rt) {
		return false
	}
	rec := g.ts.get(rt)
	return match rec.kind {
		.struct_type, .union_type, .string_type, .array, .map_type, .fixed_array { true }
		.option, .result { g.is_aggregate(rec.data.wrap.value_type) }
		else { false }
	}
}

fn (g &IRGen) is_void(t types.TypeId) bool {
	if t == types.c_tid_nothing || t <= 0 {
		return true
	}
	rt := g.base(t)
	return g.ts.is_void(rt) && !g.ts.is_ref(rt)
}

fn (g &IRGen) is_float(t types.TypeId) bool {
	rt := g.base(t)
	if g.ts.is_ref(rt) {
		return false
	}
	rec := g.ts.get(rt)
	if rec.kind == .primitive {
		p := rec.data.prim.prim
		return p == .f32 || p == .f64 || p == .untyped_float
	}
	return false
}

fn (g &IRGen) is_string(t types.TypeId) bool {
	rt := g.base(t)
	return !g.ts.is_ref(rt) && (g.ts.kind_of(rt) == .string_type || g.ts.is_builtin_string(rt))
}

fn scalar_info(class RegClass, size int, signed bool) ScalarInfo {
	return ScalarInfo{
		class:  class
		size:   size
		signed: signed
	}
}

fn prim_info(p types.Prim, ptr int) ScalarInfo {
	return match p {
		.i8 { scalar_info(.gp, 1, true) }
		.i16 { scalar_info(.gp, 2, true) }
		.i32, .int, .untyped_int { scalar_info(.gp, 4, true) }
		.i64 { scalar_info(.gp, 8, true) }
		.isize { scalar_info(.gp, ptr, true) }
		.u8, .bool, .char, .untyped_bool { scalar_info(.gp, 1, false) }
		.u16 { scalar_info(.gp, 2, false) }
		.u32, .untyped_rune { scalar_info(.gp, 4, false) }
		.u64 { scalar_info(.gp, 8, false) }
		.usize { scalar_info(.gp, ptr, false) }
		.f32 { scalar_info(.f32, 4, true) }
		.f64, .untyped_float { scalar_info(.f64, 8, true) }
		else { scalar_info(.gp, ptr, false) }
	}
}

fn (g &IRGen) scalar(t types.TypeId) ScalarInfo {
	rt := g.base(t)
	if g.ts.is_ref(rt) {
		return scalar_info(.gp, g.ptr_size(), false)
	}
	rec := g.ts.get(rt)
	return match rec.kind {
		.primitive { prim_info(rec.data.prim.prim, g.ptr_size()) }
		.enum_type { prim_info(rec.data.en.as_prim, g.ptr_size()) }
		.rune_type { scalar_info(.gp, 4, false) }
		.option, .result { g.scalar(rec.data.wrap.value_type) }
		else { scalar_info(.gp, g.ptr_size(), false) }
	}
}

pub fn (g &IRGen) ptr_size() int {
	return int(g.layout.pointer_size)
}

fn (g &IRGen) is_64bit_int(kind ArgKind, t types.TypeId) bool {
	return kind == .gp && g.scalar(t).size == 8
}

fn (g &IRGen) arg_kind(t types.TypeId) ArgKind {
	if g.is_void(t) {
		return .none
	}
	if g.is_aggregate(t) {
		return .mem
	}
	return match g.scalar(t).class {
		.gp { .gp }
		.f32 { .f32 }
		.f64 { .f64 }
	}
}

fn (g &IRGen) fields_of(t types.TypeId) []types.TypeField {
	rt := g.ts.with_refs(g.base(t), 0)
	rec := g.ts.get(rt)
	match rec.kind {
		.struct_type, .union_type {
			if rec.data.st.fields.len == 0 {
				// a struct of another module can have no fields here, then its declaration has them
				dt := g.facts.find_type(rec.data.st.ident, rec.data.st.scope_id)
				if dt > 0 {
					drec := g.ts.get(g.ts.with_refs(g.base(dt), 0))
					if (drec.kind == .struct_type || drec.kind == .union_type) && drec.data.st.fields.len > 0 {
						return drec.data.st.fields
					}
				}
			}
			return rec.data.st.fields
		}
		.string_type, .array, .map_type {
			ident := match rec.kind {
				.string_type { w.c_builtin_string_ident }
				.array { w.c_builtin_array_ident }
				else { w.c_builtin_map_ident }
			}
			bt := g.facts.find_type(ident, w.c_global_ident)
			if bt > 0 {
				brec := g.ts.get(g.resolver.resolve_type(bt))
				if brec.kind == .struct_type {
					return brec.data.st.fields
				}
			}
		}
		else {}
	}
	return []types.TypeField{}
}

fn (g &IRGen) field_offsets(t types.TypeId) []int {
	rt := g.ts.with_refs(g.base(t), 0)
	if offs := g.field_offs[int(rt)] {
		return offs
	}
	fields := g.fields_of(rt)
	offs := if g.ts.kind_of(rt) == .union_type {
		[]int{len: fields.len, @allocator: g.al}
	} else {
		g.layout.field_offsets(g.ts, fields, g.al)
	}
	g.field_offs[int(rt)] = offs
	return offs
}

struct FieldRef {
	off int
	tid types.TypeId
}

fn (g &IRGen) field(t types.TypeId, ident string) ?FieldRef {
	fields := g.fields_of(t)
	offs := g.field_offsets(t)
	bare := if ident.starts_with('@') { w.str_view(ident, 1, int(ident.len)) } else { ident }
	for i, fld in fields {
		fbare := if fld.ident.starts_with('@') { w.str_view(fld.ident, 1, int(fld.ident.len)) } else { fld.ident }
		if fld.ident == ident || fbare == bare {
			return FieldRef{
				off: offs[i]
				tid: fld.tid
			}
		}
	}
	return none
}

//
// option/result fn returns
//

struct OptResLayout {
	size    int
	align   int
	err_off int
	val_off int
	inner   types.TypeId
	is_void bool
}

fn (g &IRGen) opt_res_layout(inner types.TypeId) OptResLayout {
	ea := g.align_of(g.ierror_tid)
	err_off := align_up(1, ea)
	end := err_off + g.size_of(g.ierror_tid)
	al := ea
	is_void := g.is_void(inner)
	val_off := end
	if !is_void {
		va := g.align_of(inner)
		val_off = align_up(end, va)
		end = val_off + g.size_of(inner)
		if va > al {
			al = va
		}
	}
	return OptResLayout{
		size:    align_up(end, al)
		align:   al
		err_off: err_off
		val_off: val_off
		inner:   inner
		is_void: is_void
	}
}

fn is_opt_res(ts &types.Types, t types.TypeId) bool {
	k := ts.kind_of(t)
	return k == .option || k == .result
}

fn (g &IRGen) ret_abi(t types.TypeId) AggAbi {
	if is_opt_res(g.ts, t) {
		rl := g.opt_res_layout(g.resolver.resolve_type(g.ts.unwrap_option_result(t)))
		abi := AggAbi{
			size:      rl.size
			align:     rl.align
			in_memory: true
		}
		return abi
	}
	return g.agg_abi(t)
}

fn (g &IRGen) ret_kind(t types.TypeId) ArgKind {
	if t == types.c_tid_nothing || t <= 0 {
		return .none
	}
	if is_opt_res(g.ts, t) {
		return .mem
	}
	return g.arg_kind(t)
}

//
// data
//

// string_data_offset returns offset of `s` in program data. It adds `s` and a `0` after it on first use.
fn (g &IRGen) string_data_offset(s string) int {
	if off := g.string_offsets[s] {
		return off
	}
	off := g.data.len
	for i in 0..int(s.len) {
		g.data << s.str[i]
	}
	g.data << u8(0)
	g.string_offsets[s.clone(g.al)] = off
	return off
}

// global_offset returns the offset of the global `name` of type `t`. It adds the global on first use.
pub fn (g &IRGen) global_offset(name string, t types.TypeId) int {
	if off := g.global_offsets[name] {
		return off
	}
	off := align_up(g.globals_size, g.align_of(t))
	g.globals_size = off + g.size_of(t)
	g.global_offsets[name] = off
	g.global_types[name] = t
	return off
}

//
// fns
//

// fn_entry returns the index of fn `key`, its IR generation is queued on first use.
fn (g &IRGen) fn_entry(key string) int {
	if idx := g.fn_index[key] {
		return idx
	}
	fd := g.resolver.fn_defs[key] or {
		g.error('jit: no fn `${key}`'@(g.al))
		return -1
	}
	idx := g.fns.len
	g.fns << FnEntry{
		key: key
		ai:  fd.ai
		fe:  fd.fe
	}
	g.fn_index[key] = idx
	a := g.resolver.all_asts[fd.ai]
	fdata := a.fn_data(a.expr(fd.fe))
	if fdata.foreign_lib != '' {
		g.fns[idx].is_extern = true
		sym := if fdata.foreign_symbol != '' { fdata.foreign_symbol } else { fdata.value }
		g.fns[idx].addr = g.extern_addr(sym, g.foreign_of(fdata.value, fdata.scope_id))
	} else {
		g.worklist << idx
	}
	return idx
}

// FnState is the state of the fn IR, see `save_state`.
struct FnState {
	f        &Func = nil
	scopes   []#[string]Local
	loops    []Loop
	cur_ret  types.TypeId
	ctx_slot int
	owns_ctx bool
	ai       int
	scope    string
	g_ret    types.TypeId
	locals   #[string]types.TypeId
	refs     #[string]bool
}

fn (g &IRGen) save_state() FnState {
	return FnState{
		f:        g.f
		scopes:   g.scopes
		loops:    g.loops
		cur_ret:  g.cur_ret
		ctx_slot: g.ctx_slot
		owns_ctx: g.owns_ctx
		ai:       g.resolver.ai
		scope:    g.resolver.cur_scope
		g_ret:    g.resolver.cur_ret
		locals:   g.resolver.local_types.clone(g.al)
		refs:     g.resolver.ref_params.clone(g.al)
	}
}

fn (g &IRGen) restore_state(s FnState) {
	g.f = s.f
	g.scopes = s.scopes
	g.loops = s.loops
	g.cur_ret = s.cur_ret
	g.ctx_slot = s.ctx_slot
	g.owns_ctx = s.owns_ctx
	g.resolver.set_ai(s.ai)
	g.resolver.cur_scope = s.scope
	g.resolver.cur_ret = s.g_ret
	g.resolver.local_types = s.locals
	g.resolver.ref_params = s.refs
}

fn (g &IRGen) push_scope() {
	g.scopes << #[string]Local{@allocator: g.al}
}

fn (g &IRGen) pop_scope() {
	if g.scopes.len > 0 {
		g.scopes.pop()
	}
}

fn (g &IRGen) declare(ident string, local Local) {
	if g.scopes.len == 0 {
		g.push_scope()
	}
	g.scopes[g.scopes.len - 1][ident] = local
}

fn (g &IRGen) lookup(ident string) ?Local {
	for i := g.scopes.len - 1; i >= 0; i-- {
		if loc := g.scopes[i][ident] {
			return loc
		}
	}
	return none
}

fn (g &IRGen) begin_fn(name string) {
	g.f = new_func(name, g.al)
	g.scopes = []#[string]Local{@allocator: g.al}
	g.push_scope()
	g.loops = []Loop{@allocator: g.al}
	g.owns_ctx = false
	g.ctx_slot = g.f.new_slot(8, 8)
	g.resolver.local_types.clear()
	g.resolver.ref_params.clear()
}

fn (g &IRGen) ctx() int {
	p := g.f.slot_addr(g.ctx_slot)
	return g.f.load(.gp, p, 0, g.ptr_size(), false)
}

// copy_context_at_entry copies `context` to frame slot at fn entry if the fn modifies `context`.
fn (g &IRGen) copy_context_at_entry() {
	if !g.owns_ctx || g.context_tid <= 0 {
		return
	}
	body := g.f.insts
	g.f.insts = []Inst{cap: body.len + 8, @allocator: g.al}
	size := g.size_of(g.context_tid)
	own := g.f.new_slot(size, g.align_of(g.context_tid))
	own_addr := g.f.slot_addr(own)
	in_ptr := g.ctx()
	g.f.memcpy(own_addr, in_ptr, size)
	g.f.store(g.f.slot_addr(g.ctx_slot), 0, own_addr, g.ptr_size())
	for inst in body {
		g.f.insts << inst
	}
}

fn (g &IRGen) gen_fn(idx int) {
	entry := g.fns[idx]
	g.resolver.set_ai(entry.ai)
	fe := g.a().expr(entry.fe)
	fd := g.a().fn_data(fe)
	g.begin_fn(entry.key)
	g.resolver.cur_scope = entry.key
	g.resolver.cur_ret = fd.return_tid
	g.cur_ret = fd.return_tid
	f := g.f
	f.ret_kind = g.ret_kind(fd.return_tid)
	if f.ret_kind == .mem {
		f.ret_agg = g.ret_abi(fd.return_tid)
	}
	f.params << Param{
		kind: .gp
		slot: g.ctx_slot
	}
	if fd.captures.len > 0 {
		f.env_slot = f.new_slot(8, 8)
		off := 0
		for cap in fd.captures {
			t := g.capture_type(cap.ident, idx)
			field_t := if cap.by_ref { g.ts.ref_up(t) } else { t }
			off = align_up(off, g.align_of(field_t))
			g.declare(cap.ident, Local{
				tid:     t
				env_off: off
				by_ref:  cap.by_ref
			})
			g.resolver.local_types[cap.ident] = t
			off += g.size_of(field_t)
		}
	}
	for i, p in fd.params {
		pt := g.resolver.effective_param_type(fd, i)
		by_ref := g.ts.is_ref(pt) && !g.ts.is_ref(p.tid)
		kind := g.arg_kind(pt)
		size := if kind == .mem { g.size_of(pt) } else { 8 }
		slot := f.new_slot(if size < 8 { 8 } else { size }, if kind == .mem { g.align_of(pt) } else { 8 })
		f.params << Param{
			kind:        kind
			slot:        slot
			agg:         if kind == .mem { g.agg_abi(pt) } else { AggAbi{} }
			is_64bit:    g.is_64bit_int(kind, pt)
			scalar_size: if kind == .mem { 0 } else { g.scalar(pt).size }
		}
		g.declare(p.ident, Local{
			slot:   slot
			tid:    g.resolver.resolve_type(p.tid)
			by_ref: by_ref
		})
		g.resolver.local_types[p.ident] = g.resolver.resolve_type(p.tid)
		if by_ref {
			g.resolver.ref_params[p.ident] = true
		}
	}
	body := g.a().stmt(fd.body)
	if body.kind == .block {
		for sid in body.data.block.body {
			g.stmt(sid)
		}
	}
	if !f.is_terminated() {
		if f.ret_kind == .mem && is_opt_res(g.ts, fd.return_tid) {
			// a fn returning `!` or `?` without a value returns the ok state
			g.return_res_ok_void()
		} else if f.ret_kind == .none {
			f.emit(Inst{
				op: .ret
			})
		} else {
			f.emit(Inst{
				op: .trap
			})
		}
	}
	g.copy_context_at_entry()
	g.fns[idx].func = f
}

fn (g &IRGen) capture_type(ident string, idx int) types.TypeId {
	if caps := g.capture_types[g.fns[idx].key] {
		if t := caps[ident] {
			return t
		}
	}
	g.error('jit: unknown type of the captured variable `${ident}`'@(g.al))
	return g.ts.add_primitive(.int)
}

//
// statements
//

fn (g &IRGen) stmt(id ast.StmtId) {
	st := g.a().stmt(id)
	match st.kind {
		.block {
			if st.data.block.is_scoped {
				g.push_scope()
			}
			for sid in st.data.block.body {
				g.stmt(sid)
			}
			if st.data.block.is_scoped {
				g.pop_scope()
			}
		}
		.decl {
			g.decl_stmt(st)
		}
		.expr_stmt {
			e := g.a().expr(st.data.es.expr)
			if e.kind == .if_expr {
				g.if_expr(&e, Val{})
			} else if !g.discarded_or_call(e) {
				g.expr(st.data.es.expr)
			}
		}
		.return_stmt {
			g.return_stmt(st)
		}
		.for_stmt {
			g.for_stmt(st)
		}
		.break_stmt, .continue_stmt {
			label := st.data.scoperef.label
			for i := g.loops.len - 1; i >= 0; i-- {
				lp := g.loops[i]
				if label == '' || lp.label == label {
					g.f.jmp(if st.kind == .break_stmt { lp.break_l } else { lp.continue_l })
					break
				}
			}
			// code after a `break` is unreachable, so a new label starts it
			g.f.label(g.f.new_label())
		}
		.context_push {
			g.owns_ctx = true
			size := g.size_of(g.context_tid)
			saved := g.f.new_slot(size, g.align_of(g.context_tid))
			g.f.memcpy(g.f.slot_addr(saved), g.ctx(), size)
			g.stmt(st.data.defer.stmt_body)
			g.f.memcpy(g.ctx(), g.f.slot_addr(saved), size)
		}
		.print_stmt {
			g.error('jit: print statements are not supported')
		}
		.defer_stmt {
			panic('(${@code.file}:${@code.line}) DeferStmt should have been rewritten by CAT')
		}
		.assert_stmt, .semicolon, .mark, .error_stmt, .c_block, .struct_decl, .enum_decl, .alias_decl, .comptime_stmt, .import_stmt {}
	}
}

fn (g &IRGen) decl_stmt(st ast.Stmt) {
	s := st.data.decl
	if s.foreign_lib != '' {
		return
	}
	if s.value != ast.c_nothing {
		val := g.a().expr(s.value)
		if val.kind == .fn_expr && !g.a().fn_data(val).is_anonymous && g.a().fn_data(val).captures.len == 0 {
			return
		}
	}
	if g.unwrap_decl(st) {
		return
	}
	t := g.resolver.decl_type(st)
	if s.ident == w.c_ignore_ident {
		if s.value != ast.c_nothing {
			g.expr(s.value)
		}
		return
	}
	if !g.ts.is_unknown(t) {
		g.resolver.local_types[s.ident] = t
	}
	slot := g.f.new_slot(g.size_of(t), g.align_of(t))
	g.declare(s.ident, Local{
		slot: slot
		tid:  t
	})
	addr := g.f.slot_addr(slot)
	if s.value == ast.c_nothing {
		g.f.memzero(addr, g.size_of(t))
		return
	}
	v := g.expr_as(s.value, t)
	g.store_val(addr, 0, v, t)
}

fn (g &IRGen) store_val(addr int, off int, v Val, t types.TypeId) {
	if v.reg < 0 {
		return
	}
	if g.is_aggregate(t) {
		size := g.size_of(t)
		if off == 0 {
			g.f.memcpy(addr, v.reg, size)
		} else {
			p := g.f.binop(.add, addr, g.f.iconst(off))
			g.f.memcpy(p, v.reg, size)
		}
		return
	}
	r := g.convert(v, t)
	g.f.store(addr, off, r.reg, g.scalar(t).size)
}

fn (g &IRGen) load_val(addr int, off int, t types.TypeId) Val {
	if g.is_aggregate(t) {
		p := if off == 0 { addr } else { g.f.binop(.add, addr, g.f.iconst(off)) }
		return Val{
			reg:     p
			tid:     t
			is_addr: true
		}
	}
	info := g.scalar(t)
	return Val{
		reg: g.f.load(info.class, addr, off, info.size, info.signed)
		tid: t
	}
}

fn (g &IRGen) return_stmt(st ast.Stmt) {
	f := g.f
	if g.cur_ret != types.c_tid_nothing && is_opt_res(g.ts, g.cur_ret) {
		g.result_return(st)
		return
	}
	if st.data.es.expr == ast.c_nothing || f.ret_kind == .none {
		if st.data.es.expr != ast.c_nothing {
			g.expr(st.data.es.expr)
		}
		f.emit(Inst{
			op: .ret
		})
		return
	}
	v := g.expr_as(st.data.es.expr, g.cur_ret)
	r := if f.ret_kind == .mem { v } else { g.convert(v, g.cur_ret) }
	f.emit(Inst{
		op: .ret
		a:  r.reg
	})
}

fn (g &IRGen) for_stmt(st ast.Stmt) {
	s := st.data.for
	f := g.f
	g.push_scope()
	defer {
		g.pop_scope()
	}
	top := f.new_label()
	cont := f.new_label()
	brk := f.new_label()
	match s.style {
		.while, .for {
			if s.style == .for && s.init != ast.c_nothing {
				g.stmt(s.init)
			}
			f.label(top)
			for sid in s.prelude {
				g.stmt(sid)
			}
			if s.cond != ast.c_nothing {
				c := g.cond(s.cond)
				f.jz(c, brk)
			}
			g.loops << Loop{
				label:      s.label
				break_l:    brk
				continue_l: cont
			}
			g.loop_body(s.stmt_body)
			g.loops.pop()
			f.label(cont)
			if s.style == .for && s.incr != ast.c_nothing {
				g.expr(s.incr)
			}
			f.jmp(top)
			f.label(brk)
		}
		.for_in_range {
			t := g.resolver.infer(s.cond)
			slot := f.new_slot(g.size_of(t), g.align_of(t))
			ident := if s.ident == w.c_ignore_ident { '' } else { s.ident }
			if ident != '' {
				g.declare(ident, Local{
					slot: slot
					tid:  t
				})
				g.resolver.local_types[ident] = t
			}
			start := g.expr_as(s.cond, t)
			g.store_val(f.slot_addr(slot), 0, start, t)
			f.label(top)
			for sid in s.prelude {
				g.stmt(sid)
			}
			cur := g.load_val(f.slot_addr(slot), 0, t)
			end := g.convert(g.expr(s.incr), t)
			lt := f.setcc(if g.scalar(t).signed { .lt } else { .ult }, cur.reg, end.reg)
			f.jz(lt, brk)
			g.loops << Loop{
				label:      s.label
				break_l:    brk
				continue_l: cont
			}
			g.loop_body(s.stmt_body)
			g.loops.pop()
			f.label(cont)
			now := g.load_val(f.slot_addr(slot), 0, t)
			next := g.normalize(f.binop(.add, now.reg, f.iconst(1)), t)
			f.store(f.slot_addr(slot), 0, next, g.scalar(t).size)
			f.jmp(top)
			f.label(brk)
		}
		.for_in_array {
			g.error('jit: `for in` over an array should have been rewritten by the CAT')
		}
	}
}

fn (g &IRGen) loop_body(body_id ast.StmtId) {
	g.push_scope()
	body := g.a().stmt(body_id)
	if body.kind == .block {
		for sid in body.data.block.body {
			g.stmt(sid)
		}
	} else {
		g.stmt(body_id)
	}
	g.pop_scope()
}

// cond returns the `0`/`1` register of the condition `id`.
fn (g &IRGen) cond(id ast.ExprId) int {
	v := g.expr(id)
	if v.reg < 0 {
		return g.f.iconst(0)
	}
	if g.is_float(v.tid) {
		zero := g.f.new_reg(g.f.classes[v.reg])
		g.f.emit(Inst{
			op:  .fconst
			dst: zero
		})
		return g.f.setcc(.ne, v.reg, zero)
	}
	return v.reg
}
