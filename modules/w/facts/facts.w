// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.ast
$import w.dag
$import w.target
$import w.types

// builtin_type_of returns the (resolved) builtin type of `ident` (e.g. `array`, `map`), or `none`.
pub fn (f &Facts) builtin_type_of(ident string) ?types.TypeId {
	types_type := f.find_type(ident, w.c_global_ident)
	if types_type <= 0 {
		return none
	}
	return f.resolve_type(types_type, w.c_global_ident, ptr: false, alias: true, nested: true)
}

// target_os returns the `-os` target OS, or `''`.
pub fn (f &Facts) target_os() string {
	return f.env.target_os()
}

// target_arch returns the `-arch` target architecture, or `''`.
pub fn (f &Facts) target_arch() string {
	return f.env.target_arch()
}

// register_foreign_layout adds the declared C layout (`@[size]`, `@[align]`, `0` if not declared)
// of the `@[foreign]` struct or union `ident` in `scope_id`.
pub fn (f &Facts) register_foreign_layout(scope_id string, ident string, size int, align int) {
	key := '${scope_id}.${ident}'@(f.allocator)
	f.foreign_layouts[key] = target.CLayout{size: size, align: align}
}

// data_layout returns the target data layout, including the layout of the builtin `array`/`map` types.
pub fn (f &Facts) data_layout() target.DataLayout {
	dl := target.for_target(f.target_os(), f.target_arch())
	// NOTE: the host clones `foreign_layouts` here - a W map is reference backed, so the
	// layout reads the registrations instead of copying them
	dl.foreign.free()
	dl.foreign = f.foreign_layouts
	array_type := f.builtin_type_of(w.c_builtin_array_ident) or { return dl }
	map_type := f.builtin_type_of(w.c_builtin_map_ident) or { return dl }
	dl.set_builtin_types(f.types_reg, array_type, map_type)
	return dl
}

// ObjKind tells what a scope object is
pub enum ObjKind {
	var_obj
	fn_obj
	type_obj
}

// ObjectRec is one scope entry (a var, fn or type), flattened
pub struct ObjectRec {
	kind    ObjKind
	ident   string
	tid     types.TypeId // var type / fn signature / the type itself
	// the host's `Var.hints`/`Var.foreign`, flattened
	hints   w.Hints
	// NOTE: port: W has no option fields, the host's `Var.foreign ?Foreign`, `foreign.type == 0` = none
	foreign types.Foreign
}

// CFlagKind tells what a `$c <lib> { ... }` block entry is
pub enum CFlagKind {
	line // a raw `#...` C prologue line
	cflag // `$flag .c <text>`
	ldflag // `$flag .ld <text>`
}

// CFlag is one recorded `$c <lib> { ... }` block entry
pub struct CFlag {
	kind CFlagKind
	lib  string
	text string
}

// ModuleAst is one imported module: its alias name ('' for the builtin module) and its `ast.Ast`.
pub struct ModuleAst {
	alias_name    string
	code_ast      &ast.Ast = nil
	register_only bool // register decls/sigs but compile no bytecode (the C backend's builtin merge)
}

// free_module_asts frees the `ast.Ast` of every module.
pub fn (f &Facts) free_module_asts() {
	for _, m in f.modules {
		if m.code_ast != nil {
			m.code_ast.free()
		}
	}
}

// module_alias_for returns the module alias whose AST has scope id `ast_scope_id`.
pub fn (f &Facts) module_alias_for(ast_scope_id string) ?string {
	for mk, m in f.modules {
		if m.code_ast.scope_id == ast_scope_id {
			return mk
		}
	}
	return none
}

// is_module_ident returns `true` if `ident` is a module identifier in scope `scope_id`.
pub fn (f &Facts) is_module_ident(ident string, scope_id string) bool {
	_ := f.module_key_of(ident, scope_id) or { return false }
	return true
}

// is_module_key returns `true` if `mod_key` is a key of a (imported) module.
pub fn (f &Facts) is_module_key(mod_key string) bool {
	return mod_key != '' && mod_key in f.modules && f.modules[mod_key].alias_name == mod_key
}

// module_key_of returns the key of the module `alias_name` in scope `scope_id`, or `none`.
pub fn (f &Facts) module_key_of(alias_name string, scope_id string) ?string {
	if key := f.imported_module_key(alias_name, scope_id) {
		return key
	}
	if f.is_module_key(alias_name) {
		return alias_name
	}
	return none
}

// is_imported_module returns `true` if a module is `$import`ed as `alias_name` in scope `scope_id`.
pub fn (f &Facts) is_imported_module(alias_name string, scope_id string) bool {
	_ := f.imported_module_key(alias_name, scope_id) or { return false }
	return true
}

// imported_module_key returns the key of the module `$import`ed as `alias_name` visible in scope `scope_id`, or `none`.
pub fn (f &Facts) imported_module_key(alias_name string, scope_id string) ?string {
	if !f.aliases_copied && alias_name !in f.alias_names {
		return none
	}
	sid := scope_id
	if q := sid.index(w.c_scope_qualifier) {
		sid = w.str_view(sid, 0, q)
	}
	si := -1
	for sid != '' {
		pos := f.scope_pos[sid]
		if pos > 0 {
			si = pos - 1
			break
		}
		sid = parent_scope_id(sid)
	}
	for si >= 0 {
		s := &f.scopes[si]
		if s.obj_pos.len > 0 {
			oi := s.obj_pos[alias_name] - 1
			if oi >= 0 && s.objects[oi].kind == .var_obj {
				return none
			}
		}
		if s.imports.len > 0 && alias_name in s.imports {
			return s.imports[alias_name]
		}
		si = s.parent
	}

	return none
}

// qualified_scope_id returns the scope id of a module, or `none`.
pub fn (f &Facts) qualified_scope_id(scope_id string) ?string {
	q := scope_id.index(w.c_scope_qualifier) or { return scope_id }
	module_ast := f.module_ast_of(w.str_view(scope_id, q + 1, int(scope_id.len)), w.str_view(scope_id, 0, q)) or {
		return none
	}
	return module_ast.scope_id
}

// add_module_alias adds the `$import` alias `alias_name` of the module `mod_key` to the scope `scope_id`.
pub fn (f &Facts) add_module_alias(scope_id string, alias_name string, mod_key string) {
	si := f.scope_index(scope_id)
	imports := f.scopes[si].imports
	alias_key := f.intern_copy(alias_name)
	imports[alias_key] = f.intern_copy(mod_key)
	f.alias_names[alias_key] = true
	f.scopes[si].imports = imports
}

// Facts tracks scopes and code-wide flags
pub struct Facts {
	inputs           []w.Input
	modules          #[string]ModuleAst // key = alias (`builtin` for the builtin module), in import order
	scopes           []Scope

	scope_pos        #[string]int // scope name -> position in `scopes` + 1
	env              &w.BuildEnv = nil // build configuration for current compile
	scope_ids        []string // interned scope paths
	scope_id_pos     #[string]int // interned scope path -> position in `scope_ids` + 1
	key              []string // current scope segment stack
	key_id           string // optimize help for `cur_scope_id`
	key_dirty        bool // optimize help for `cur_scope_id`
	code             Code
	stats            Stats // active stats for the *current* parsed/finalized AST
	ast_stats        #[string]Stats
	module_scopes    #[string][]string // key: module key -> names of the scopes its import made (its scope table)
	c_flags          []CFlag
	addr_taken       #[string]bool // `x`/`f` of `&x`, `&x.f`, `&x[i]`
	addr_taken_known bool
	alias_names      #[string]bool // module alias names (`y` in `$import x as y`)
	aliases_copied   bool // `alias_names` may miss imports copied from other facts
	foreign_layouts  #[string]target.CLayout // Layout declared by `@[foreign: <lib>; size: <bytes>]`, key: `<scope_id>.<ident>`
	access_table     #[string]&AccessTable // key = the AST's scope_id
	types_reg        &types.Types = nil
	solver           dag.Solver
	// key `<tid>|<scope_id>|<ptr>|<alias>`
	nested_resolved  #[string]types.TypeId

	nested_resolving #[string]types.TypeId
	nested_cut       #[types.TypeId]bool
	owner            &Facts = nil

	transferred      #[string]bool
	allocator        mem.Allocator
}

// new_facts returns a heap allocated `Facts` with the `global` scope and the builtin types pre-registered.
pub fn new_facts(types_reg &types.Types, allocator mem.Allocator) &Facts {
	return make_facts(types_reg, allocator, nil)
}

// make_facts returns a heap allocated `Facts` interning into `owner`'s pool (its own if `nil`).
fn make_facts(types_reg &types.Types, allocator mem.Allocator, owner &Facts) &Facts {
	f := &Facts{
		owner:            owner
		types_reg:        types_reg
		inputs:           []w.Input{cap: 4, @allocator: allocator}
		modules:          #[string]ModuleAst{@allocator: allocator}
		scopes:           []Scope{cap: 32, @allocator: allocator}
		scope_pos:        #[string]int{@allocator: allocator}
		scope_ids:        []string{cap: 32, @allocator: allocator}
		scope_id_pos:     #[string]int{@allocator: allocator}
		key:              []string{cap: 8, @allocator: allocator}
		ast_stats:        #[string]Stats{@allocator: allocator}
		module_scopes:    #[string][]string{@allocator: allocator}
		c_flags:          []CFlag{@allocator: allocator}
		addr_taken:       #[string]bool{@allocator: allocator}
		alias_names:      #[string]bool{@allocator: allocator}
		foreign_layouts:  #[string]target.CLayout{@allocator: allocator}
		access_table:     #[string]&AccessTable{@allocator: allocator}
		solver:           dag.make(allocator)
		nested_resolved:  #[string]types.TypeId{@allocator: allocator}
		nested_resolving: #[string]types.TypeId{@allocator: allocator}
		nested_cut:       #[types.TypeId]bool{@allocator: allocator}
		transferred:      #[string]bool{@allocator: allocator}
		allocator:        allocator
		@allocator:       allocator
	}

	// the host's `c_default_key`: the program is the `main` module
	f.key << w.c_global_ident
	f.key << w.c_main_fn_ident
	f.key_id = f.intern(w.c_main_fn_scope.clone(allocator))
	f.scopes << Scope{
		name:    w.c_global_ident
		objects: []ObjectRec{cap: 16, @allocator: allocator}
		obj_pos: #[string]int{@allocator: allocator}
		imports: #[string]string{@allocator: allocator}
	}
	f.scope_pos[w.c_global_ident] = f.scopes.len
	f.init_builtin_types()
	return f
}

// init_builtin_types registers the builtin primitive types in the `global` scope.
pub fn (f &Facts) init_builtin_types() {
	if f.types_reg == nil || f.find_in_scope('int', w.c_global_ident).found() {
		return
	}
	// NOTE: builtin complex types like `context`, `array` or `string` is not pre-registered here
	// they are defined as a builtin structs in modules/builtin/*.
	// Type annotations are handled by the short-circuit in parser/types.v.
	for _, prim in [15]types.Prim{.bool, .i8, .i16, .i32, .int, .i64, .u8, .u16, .u32, .u64, .f32, .f64, .isize, .usize, .char} {
		f.insert(w.c_global_ident, ObjectRec{kind: .type_obj, ident: types.prim_name(prim), tid: f.types_reg.add_primitive(prim)})
	}
	// `void` is special in that it should ONLY occur together with `&` for `&void` void pointers.
	f.insert(w.c_global_ident, ObjectRec{kind: .type_obj, ident: w.c_builtin_void_ident, tid: f.types_reg.tid_void()})
	f.insert(w.c_global_ident, ObjectRec{kind: .type_obj, ident: 'nil', tid: f.types_reg.tid_nil()})
}

c_builtin_scope_sub :: 'global.builtin.' // `w.c_builtin_scope` + `.`

// new_module_facts returns the `Facts` of a module being imported (the host's `Facts.new()` in
// `comptime_import_module`), interning into the root `Facts` of `owner`.
pub fn new_module_facts(owner &Facts) &Facts {
	f := make_facts(owner.types_reg, owner.allocator, owner.root())
	f.env = owner.env
	return f
}

// root returns the `Facts` that owns the interned scope paths and the `nested` resolve caches.
pub fn (f &Facts) root() &Facts {
	if f.owner != nil {
		return f.owner
	}
	return f
}

// transfer_scope copies the scope `name` of `src` into `f` (the host shares the `&Scope`).
pub fn (f &Facts) transfer_scope(src &Facts, name string) {
	spos := src.scope_pos[name]
	if spos == 0 {
		return
	}
	si := f.scope_index(name)
	f.scopes[si].objects.free()
	f.scopes[si].obj_pos.free()
	f.scopes[si].objects = src.scopes[spos - 1].objects.clone(f.allocator)
	f.scopes[si].obj_pos = src.scopes[spos - 1].obj_pos.clone(f.allocator)
	f.scopes[si].imports.free()
	f.scopes[si].imports = src.scopes[spos - 1].imports.clone(f.allocator)
	f.aliases_copied = true
	f.transferred[name] = true
}

// transfer_object copies the object `ident` of the `src` scope `scope_id` into the same scope of `f`.
pub fn (f &Facts) transfer_object(src &Facts, scope_id string, ident string) {
	r := src.find_in_scope(ident, scope_id)
	if r.found() {
		f.insert(scope_id, src.object_at(r.si, r.oi))
	}
}

@[params]
pub struct MergeConfig {
	add_stats bool = true
}

pub struct ModuleFacts {
	scopes          []Scope
	transferred     #[string]bool
	solver          dag.Solver
	modules         #[string]ModuleAst
	ast_stats       #[string]Stats
	stats           Stats
	code            Code
	c_flags         []CFlag
	foreign_layouts #[string]target.CLayout
	inputs          []w.Input
	module_scopes   #[string][]string
}

pub fn (f &Facts) module_facts(parent &Facts, module_key string) ModuleFacts {
	al := f.allocator
	d := ModuleFacts{
		scopes:          []Scope{cap: f.scopes.len, @allocator: al}
		transferred:     #[string]bool{@allocator: al}
		solver:          f.solver
		modules:         #[string]ModuleAst{@allocator: al}
		ast_stats:       #[string]Stats{@allocator: al}
		stats:           f.stats
		code:            f.code
		c_flags:         f.c_flags
		foreign_layouts: #[string]target.CLayout{@allocator: al}
		inputs:          []w.Input{@allocator: al}
		module_scopes:   #[string][]string{@allocator: al}
	}
	f.solver = dag.make(al)
	f.c_flags = []CFlag{@allocator: al}
	for i, sc in f.scopes {
		if sc.name.starts_with(c_builtin_scope_sub) {
			continue
		}
		d.scopes << sc
		if sc.name in f.transferred {
			d.transferred[sc.name] = true
		}
		f.scopes[i].objects = []ObjectRec{}
		f.scopes[i].obj_pos = #[string]int{}
		f.scopes[i].imports = #[string]string{}
	}
	for mk, m in f.modules {
		if mk == module_key {
			continue
		}
		if mk in parent.modules {
			// an empty AST does not replace module (could be all templates)
			if m.code_ast.body.len == 0 || parent.modules[mk].code_ast == m.code_ast {
				continue
			}
		}
		d.modules[mk] = m
	}
	for mk, st in f.ast_stats {
		if mk != module_key {
			d.ast_stats[mk] = st
		}
	}
	for k, layout in f.foreign_layouts {
		d.foreign_layouts[k] = layout
	}
	for i := parent.inputs.len; i < f.inputs.len; i++ {
		d.inputs << f.inputs[i]
	}
	for mk, names in f.module_scopes {
		if !(mk in parent.module_scopes) {
			d.module_scopes[mk] = names.clone(al)
		}
	}
	return d
}

pub fn (f &Facts) apply_module_import(d ModuleFacts, module_key string) {
	nested := #[string]bool{@allocator: f.allocator}
	for mk, names in d.module_scopes {
		if mk in f.module_scopes {
			f.module_scopes[mk].free()
		}
		f.module_scopes[mk] = names
		for _, name in names {
			nested[name] = true
		}
	}
	d.module_scopes.free()
	own := []string{cap: d.scopes.len, @allocator: f.allocator}
	for _, sc in d.scopes {
		// NOTE: port: scopes `transfer_scopes` copied in come back with the import, they belong to other modules
		if !(sc.name in nested) && !(sc.name in d.transferred) {
			own << sc.name
		}
	}
	nested.free()
	if module_key in f.module_scopes {
		f.module_scopes[module_key].free()
	}
	f.module_scopes[module_key] = own
	for i, sc in d.scopes {
		// global.builtin top-level objects to global
		if sc.name == w.c_builtin_scope {
			f.merge_scope_objects(w.c_global_ident, sc)
		} else if f.scope_pos[sc.name] > 0 && !(sc.name in d.transferred) {
			f.merge_scope_objects(sc.name, sc)
		} else {
			// a new or transferred scope moves over
			si := f.scope_index(sc.name)
			f.scopes[si].objects.free()
			f.scopes[si].obj_pos.free()
			f.scopes[si].imports.free()
			f.scopes[si].objects = sc.objects
			f.scopes[si].obj_pos = sc.obj_pos
			f.scopes[si].imports = sc.imports
			f.aliases_copied = true
			continue
		}
		d.scopes[i].objects.free()
		d.scopes[i].obj_pos.free()
		d.scopes[i].imports.free()
	}
	d.scopes.free()
	d.transferred.free()
	f.solver.merge(d.solver)
	d.solver.free()
	for mk, m in d.modules {
		f.modules[mk] = m
	}
	d.modules.free()
	f.code.merge(d.code)
	for mk, st in d.ast_stats {
		f.ast_stats[mk] = st
	}
	d.ast_stats.free()
	if !(module_key in f.ast_stats) {
		f.ast_stats[module_key] = d.stats
	}
	for _, cf in d.c_flags {
		if f.has_c_flag(cf) {
			f.allocator.free(cf.text.str)
		} else {
			f.c_flags << cf
		}
	}
	d.c_flags.free()
	for k, layout in d.foreign_layouts {
		if !(k in f.foreign_layouts) {
			f.foreign_layouts[k] = layout
		}
	}
	d.foreign_layouts.free()
	for _, input in d.inputs {
		f.inputs << input
	}
	d.inputs.free()
}

// merge merges module `Facts` `src` into `f`, `src` is left to `free`.
pub fn (f &Facts) merge(src &Facts, config MergeConfig) {
	for i, s in src.scopes {
		// global.builtin top-level objects to global
		if s.name == w.c_builtin_scope {
			f.merge_scope_objects(w.c_global_ident, s)
			continue
		}
		if s.name.starts_with(c_builtin_scope_sub) {
			continue
		}
		dpos := f.scope_pos[s.name]
		if dpos > 0 && !(s.name in src.transferred) {
			f.merge_scope_objects(s.name, s)
			continue
		}
		// NOTE: port: a new or transferred scope moves over, the host adds or shares the `&Scope`
		si := f.scope_index(s.name)
		f.scopes[si].objects.free()
		f.scopes[si].obj_pos.free()
		f.scopes[si].imports.free()
		f.scopes[si].objects = s.objects
		f.scopes[si].obj_pos = s.obj_pos
		f.scopes[si].imports = s.imports
		f.aliases_copied = true
		src.scopes[i].objects = []ObjectRec{}
		src.scopes[i].obj_pos = #[string]int{}
		src.scopes[i].imports = #[string]string{}
	}

	f.solver.merge(src.solver)

	for mk, src_mod in src.modules {
		if !(mk in f.modules) {
			f.modules[mk] = src_mod
		}
	}

	f.code.merge(src.code)

	if config.add_stats {
		f.stats.add(src.stats)
	}
	for mk, src_ast_stats in src.ast_stats {
		if !(mk in f.ast_stats) {
			f.ast_stats[mk] = src_ast_stats
		}
	}

	kept := []CFlag{@allocator: src.allocator}
	for _, cf in src.c_flags {
		if f.has_c_flag(cf) {
			kept << cf
		} else {
			f.c_flags << cf
		}
	}
	src.c_flags.free()
	src.c_flags = kept

	// NOTE: port: the host keeps no `@[foreign]` layout of a nested `$import`/`$load`
	f.copy_inputs_from(src)
	for k, layout in src.foreign_layouts {
		if !(k in f.foreign_layouts) {
			f.foreign_layouts[k] = layout
		}
	}
}

// merge_scope_objects adds the objects of `src` missing in the scope `scope_id` (the host's `Scope.merge`, first wins).
fn (f &Facts) merge_scope_objects(scope_id string, src Scope) {
	for _, obj in src.objects {
		f.insert(scope_id, obj)
	}
	for alias_name, mod_key in src.imports {
		f.add_module_alias(scope_id, alias_name, mod_key)
	}
}

// has_c_flag returns `true` if `cf` is recorded in `f`.
fn (f &Facts) has_c_flag(cf CFlag) bool {
	for _, have in f.c_flags {
		if have.kind == cf.kind && have.lib == cf.lib && have.text == cf.text {
			return true
		}
	}
	return false
}

// free frees every facts owned resource, including the interned scope paths.
// Views into them (AST scope ids, scope names) are invalid afterwards.
pub fn (f &Facts) free() {
	for _, s in f.scopes {
		s.objects.free()
		s.obj_pos.free()
		s.imports.free()
	}
	f.scopes.free()
	f.scope_pos.free()
	for _, sid in f.scope_ids {
		f.allocator.free(sid.str)
	}
	f.scope_ids.free()
	f.scope_id_pos.free()
	f.key.free()
	f.modules.free()
	for _, cf in f.c_flags {
		// the parser hands the recorded text over (see `Parser.c_block`)
		f.allocator.free(cf.text.str)
	}
	f.c_flags.free()
	f.inputs.free()
	f.ast_stats.free()
	for _, names in f.module_scopes {
		names.free()
	}
	f.module_scopes.free()
	f.foreign_layouts.free()
	f.access_table.free_tables()
	f.solver.free()
	for k, _ in f.nested_resolved {
		f.allocator.free(k.str)
	}
	f.nested_resolved.free()
	for k, _ in f.nested_resolving {
		f.allocator.free(k.str)
	}
	f.nested_resolving.free()
	f.nested_cut.free()
	f.transferred.free()
	f.addr_taken.free()
	f.alias_names.free()
	al := f.allocator
	al.free(f)
}

// record_c_flag records a single entry of a `$c <lib> { ... }` block.
// `@code.root` resolves to *entry file*'s directory.
// `@code.dir` resolves to directory of the *source file* the `$flag` is in.
// NOTE: port: `f` owns `text` (freed in `Facts.free`)
pub fn (f &Facts) record_c_flag(kind CFlagKind, lib string, text string, pos w.Pos) {
	if kind == .line && !text.starts_with('#') {
		panic('(${@code.file}:${@code.line}) a `\$c` raw C line must start with `#`, got `${text}`')
	}
	resolved := text
	if text.contains('@code.') {
		// derrive directory from the `pos` of the `$c` block
		with_root := text.replace('@code.root', f.code_root(), f.allocator)
		resolved = with_root.replace('@code.dir', f.code_dir(pos.input_id), f.allocator)
		f.allocator.free(with_root.str)
		f.allocator.free(text.str)
	}
	f.c_flags << CFlag{
		kind: kind
		lib:  f.intern_copy(lib)
		text: resolved
	}
}

pub fn (f &Facts) update_usage(parent_scope_id string, ident_scope_id string, call_usage Usage) {
	f.add_synthetic(w.c_main_fn_scope_id, Access{
		kind:            .fn_call
		parent_scope_id: parent_scope_id
		target_scope_id: ident_scope_id
		contrib:         call_usage
	}, f.allocator)
}

// TODO: this is currently only used for some last stage sanity checks
pub fn (f &Facts) calls() #[string]Usage {
	call_s := #[string]Usage{@allocator: f.allocator}
	for _, t in f.access_table {
		for _, a in t.access {
			f.merge_access_into(call_s, a)
		}
		for _, a in t.synthetic {
			f.merge_access_into(call_s, a)
		}
	}
	return call_s
}

fn (f &Facts) merge_access_into(call_s #[string]Usage, a Access) {
	if a.target_scope_id == '' {
		return
	}
	if a.kind == .const_ref || a.kind == .type_ref {
		// currently only const / type references are tracked for reachability
		return
	}
	if a.contrib.references == 0 && a.contrib.rt_calls == 0 && a.contrib.ct_calls == 0 {
		// E.g. `.field` currently have no usage tracking
		return
	}

	key := parent_scope_id(a.target_scope_id)
	ident := last_scope_segment(a.target_scope_id)
	// TODO: type hint is needed, an untyped `if` expression declaration loses its string type for the `${lookup}` interpolation below
	lookup :string: if key != '' { key } else { a.target_scope_id }
	// NOTE: the host looks the target up with `find_type_or_error`, where a fn declaration
	// is a `types.FnType` object; the port's scope objects carry the TypeId instead
	r := f.find_object(ident, lookup)
	if !r.found() {
		// NOTE: leave this panic alone. It is a good at revealing / checking for missing types.
		//
		// Often the panic can be "worked around" in higher layers of the code.
		// For example: call sites should avoid calling `Facts.calls()` on an AST / program that has errors
		panic('(${@code.file}:${@code.line}) unknown type: could not find object identifier "${ident}" from scope id "${lookup}"')
	}
	ident_tid := f.object_at(r.si, r.oi).tid
	if ident_tid <= 0 || f.types_reg == nil {
		return
	}
	if f.types_reg.kind_of(ident_tid) != .fn_type {
		return
	}
	usage := if a.target_scope_id in call_s {
		call_s[a.target_scope_id]
	} else {
		Usage{}
	}
	is_recursive := usage.is_recursive || a.parent_scope_id == a.target_scope_id
	call_s[a.target_scope_id] = Usage{
		is_recursive: is_recursive
		references:   usage.references + a.contrib.references
		rt_calls:     usage.rt_calls + a.contrib.rt_calls
		ct_calls:     usage.ct_calls + a.contrib.ct_calls
	}
}

// copy_inputs_from copies the input registry from src into f so that input_ids
// stamped by src's lexer can be resolved by f (e.g. for relative $load paths).
pub fn (f &Facts) copy_inputs_from(src &Facts) {
	f.inputs.free()
	f.inputs = src.inputs.clone(f.allocator)
}

pub fn (f &Facts) register_input(input w.Input) w.InputId {
	// NOTE: for files, reuse id if it is already registered
	if input.type == .file {
		for i, existing_input in f.inputs {
			if existing_input.source == input.source {
				return w.InputId(u16(i + 1))
			}
		}
	}
	f.inputs << w.Input{
		source:    f.intern(input.source.clone(f.allocator))
		buffer_u8: input.buffer_u8
		type:      input.type
	}
	return w.InputId(u16(f.inputs.len))
}

pub fn (f &Facts) get_input(id w.InputId) ?w.Input {
	i := int(id) - 1
	if i < 0 || i >= f.inputs.len {
		return none
	}
	return f.inputs[i]
}

// WARNING:only use for the specific parallel jobs in `do_parse_job` in `cat/parallel_notd_no_parallel.v`...
// set_input_parallel_use_only stores `input` at fixed `id` slots so inputs in Facts in worker threads resolves the
// same input_ids as the Facts that registered the input...
pub fn (f &Facts) set_input_parallel_use_only(id w.InputId, input w.Input) {
	if id == 0 {
		return
	}
	for f.inputs.len < int(id) {
		f.inputs << w.Input{}
	}
	f.inputs[int(id) - 1] = input
}

// code_root returns the absolute directory of the "main" input file (same as `@code.root`).
pub fn (f &Facts) code_root() string {
	if input := f.get_input(w.InputId(u16(1))) {
		if input.type == .file {
			rp := os.real_path(input.source, f.allocator)
			dir := f.intern(os.dir(rp, f.allocator))
			f.allocator.free(rp.str)
			return dir
		}
	}
	// NOTE: CWD for e.g. string input programs (W has no `os.getwd`)
	return f.intern(os.real_path('.', f.allocator))
}

// code_dir returns the absolute directory of the input file `input_id` (same as `@code.dir`), or `code_root()`
// if the input is not a file.
pub fn (f &Facts) code_dir(input_id w.InputId) string {
	if input := f.get_input(input_id) {
		if input.type == .file {
			rp := os.real_path(input.source, f.allocator)
			dir := f.intern(os.dir(rp, f.allocator))
			f.allocator.free(rp.str)
			return dir
		}
	}
	return f.code_root()
}

// FindConfig configures a `find_object` / `find_type` lookup.
@[params]
pub struct FindConfig {
	refs             bool
	var_refs         bool = true
	skip_type_scopes bool // skip `<scope>.<Type>` scopes (the ones containing e.g. struct fields and methods)
	module_local     bool // stop *before* `global` for specific module scope lookups
	module_scopes    bool
	skip_fns         bool // skip fn declarations
}

// has_dot returns `true` if `s` contains a `.`.
fn has_dot(s string) bool {
	for i := 0; i < int(s.len); i = i + 1 {
		if s.at(i) == u8(46) { // `.`
			return true
		}
	}
	return false
}

// find_object looks `ident` up from `scope_id` walking parent scopes towards `global`.
pub fn (f &Facts) find_object(ident string, scope_id string, config FindConfig) ObjRef {
	if scope_id.contains(w.c_scope_qualifier) {
		mod_scope_id := f.qualified_scope_id(scope_id) or { return ObjRef{} }
		return f.find_object(ident, mod_scope_id, FindConfig{
			...config
			module_local: true
		})
	}
	sid := scope_id
	si := -1
	for sid != '' {
		pos := f.scope_pos[sid]
		if pos > 0 {
			si = pos - 1
			break
		}
		next := parent_scope_id(sid)
		is_type := next != '' && w.is_type_scope_ident_at(sid, int(next.len) + 1)
		if config.module_local && !has_dot(next) && !(config.skip_type_scopes && is_type) {
			// stop *before* `global` for specific module scope lookups
			return ObjRef{}
		}
		sid = next
	}
	for si >= 0 {
		s := &f.scopes[si]
		if config.skip_type_scopes && s.is_type && !f.is_fn_body_scope(si) {
			si = s.parent
			continue
		}
		if s.obj_pos.len > 0 {
			oi := s.obj_pos[ident] - 1
			if oi >= 0 && !(config.skip_fns && s.objects[oi].kind == .fn_obj) {
				return ObjRef{si: si, oi: oi}
			}
		}
		if config.module_local && (s.parent < 0 || f.scopes[s.parent].parent < 0) {
			// stop *before* `global` for specific module scope lookups
			return ObjRef{}
		}
		si = s.parent
	}
	if config.module_scopes {
		// Search imported module scopes
		for mod_alias, _ in f.modules {
			mod_scope := '${w.c_global_ident}.${mod_alias}'
			r := f.find_object(ident, mod_scope)
			context.@allocator.free(mod_scope.str)
			if r.found() {
				return r
			}
		}
	}
	return ObjRef{}
}

fn (f &Facts) is_fn_body_scope(si int) bool {
	s := &f.scopes[si]
	if s.parent < 0 {
		return false
	}
	last_dot := -1
	for i := int(s.name.len) - 1; i >= 0; i-- {
		if s.name.at(i) == `.` {
			last_dot = i
			break
		}
	}
	// view of last segment, no allocation
	seg := string{
		str: s.name.str + last_dot + 1
		len: s.name.len - u32(last_dot + 1)
	}
	p := &f.scopes[s.parent]
	oi := p.obj_pos[seg] - 1
	return oi >= 0 && p.objects[oi].kind == .fn_obj
}

// module_of returns the AST of module `alias`, or `none`.
// NOTE: port: `alias` is a W keyword, the host's `alias` parameter is `alias_name`
pub fn (f &Facts) module_of(alias_name string) ?&ast.Ast {
	if alias_name !in f.modules {
		return none
	}
	return f.modules[alias_name].code_ast
}

// module_aliases returns the aliases of the merged modules in import order (dependencies first).
// NOTE: port: the host's `facts.modules.keys()`, W maps have no `keys()`
pub fn (f &Facts) module_aliases(al mem.Allocator) []string {
	aliases := []string{cap: f.modules.len, @allocator: al}
	for mod_alias, _ in f.modules {
		aliases << mod_alias
	}
	return aliases
}

// module_ast_of returns the AST of the module `alias_name` in scope `scope_id` (see `module_key_of`).
pub fn (f &Facts) module_ast_of(alias_name string, scope_id string) ?&ast.Ast {
	return f.module_of(f.module_key_of(alias_name, scope_id) or { return none })
}

// call_expr_fn_name returns the name of the fn the call `expr` calls.
pub fn (f &Facts) call_expr_fn_name(code_ast &ast.Ast, expr ast.Expr) string {
	callee := code_ast.expr(expr.data.call.left)
	return match callee.kind {
		.ident {
			callee.data.ident.value
		}
		.member {
			callee.data.ident.value
		}
		else {
			'<unknown>'
		}
	}
}

// find_type returns the TypeId of type `ident` looked up from `scope_id`, or -1.
// (the port's `types.Type`-less analogue of V's `Facts.find_type`).
pub fn (f &Facts) find_type(ident string, scope_id string, config FindConfig) types.TypeId {
	r := f.find_object(ident, scope_id, config)
	if !r.found() {
		return -1
	}
	obj := f.object_at(r.si, r.oi)
	if obj.kind != .type_obj {
		return -1
	}
	if obj.tid <= 0 {
		return -1
	}
	return obj.tid
}

pub struct FindTypeOrErrorRetRes {
	tid        types.TypeId
	scope_name string
}

// find_type_or_error returns the type of `ident` looked up from `scope_id` and the scope it is declared in.
// NOTE: port: a fn object answers too, the host's scope objects are `types.FnType`s
// NOTE: port: W has no tuples
pub fn (f &Facts) find_type_or_error(ident string, scope_id string, config FindConfig) !FindTypeOrErrorRetRes {
	r := f.find_object(ident, scope_id, config)
	if r.found() {
		obj := f.object_at(r.si, r.oi)
		if obj.kind != .var_obj && obj.tid > 0 {
			return FindTypeOrErrorRetRes{
				tid:        obj.tid
				scope_name: f.scopes[r.si].name
			}
		}
	}
	return error('(${@code.file}:${@code.line}) could not find type identifier "${ident}" from scope id "${scope_id}"'@error)
}

// c_resolve_nested_max_depth guards `resolve_type`'s `nested` walk against self referencing types.
c_resolve_nested_max_depth :: 16

@[params]
pub struct ResolveTypeOptions {
	ptr          bool = true // unwrap Pointer types (`refs > 0` any leading `&<Type>`)
	alias        bool // follow `Alias.target_type` chains
	nested       bool // recurse into types than can contain return types, fields and/or methods
	nested_depth u8
}

// resolve_type returns `tid` with tref/deferred references resolved through the scope tree
// (the port's analogue of V's `Facts.resolve_type`, id-threaded).
@[inline]
pub fn (f &Facts) resolve_type(tid types.TypeId, scope_id string, opts ResolveTypeOptions) types.TypeId {
	return f.resolve_type_at(tid, scope_id, opts.ptr, opts.alias, opts.nested, int(opts.nested_depth))
}

// resolve_type_at is `resolve_type` at the `nested` walk depth `nested_depth`.
fn (f &Facts) resolve_type_at(tid types.TypeId, scope_id string, ptr bool, follow_alias bool, nested bool, nested_depth int) types.TypeId {
	if f.types_reg == nil || tid <= 0 {
		return tid
	}
	return f.resolve_resolved(f.resolve_tref(tid, scope_id), scope_id, ptr, follow_alias, nested, nested_depth)
}

// resolve_tref resolves a tref/deferred `tid` to its declared type (keeping `&` depth).
fn (f &Facts) resolve_tref(tid types.TypeId, scope_id string) types.TypeId {
	ts := f.types_reg
	rec := ts.get(tid)
	if rec.kind == .tref || rec.kind == .deferred {
		if rec.data.type_name.poly_args.len > 0 {
			// a `.<...>` instance reference resolves to its baked declaration, the template
			// declaration must not answer for it
			return tid
		}
		lookup := if rec.data.type_name.scope_id != '' { rec.data.type_name.scope_id } else { scope_id }
		found := f.find_type(rec.data.type_name.ident, lookup,
			module_local:     rec.data.type_name.has_module_prefix
			skip_type_scopes: true
			skip_fns:         true
		)
		if found > 0 {
			return ts.with_refs(found, ts.refs(found) + rec.refs)
		}
	}
	return tid
}

// resolve_resolved finishes `resolve_type` on an already-`resolve_tref`'ed `tid`.
fn (f &Facts) resolve_resolved(tid types.TypeId, scope_id string, ptr bool, follow_alias bool, nested bool, nested_depth int) types.TypeId {
	ts := f.types_reg
	rec := ts.get(tid)
	if follow_alias && rec.kind == .alias_type {
		aliased := f.resolve_type_at(rec.data.al.value_type, scope_id, ptr, follow_alias, nested, nested_depth)
		if rec.refs == 0 || ptr {
			return aliased
		}
		return ts.with_refs(aliased, ts.refs(aliased) + rec.refs)
	}
	if ptr && ts.is_ref(tid) {
		return f.resolve_type_at(ts.with_refs(tid, 0), scope_id, ptr, follow_alias, nested, nested_depth)
	}
	if nested {
		return f.resolve_nested(tid, scope_id, ptr, follow_alias, nested_depth)
	}
	return tid
}

fn (f &Facts) resolve_field_type(tid types.TypeId, scope_id string, ptr bool, follow_alias bool, nested_depth int) types.TypeId {
	resolved := f.resolve_tref(tid, scope_id)
	// Guard against recursive pointer fields (e.g. `struct St { st &St }`)
	if f.types_reg.is_ref(resolved) {
		return f.resolve_resolved(resolved, scope_id, ptr, follow_alias, false, nested_depth)
	}
	return f.resolve_resolved(resolved, scope_id, ptr, follow_alias, true, nested_depth)
}

// NOTE: keep private - all type resolving should go through `resolve_type`.
// NOTE: port: registers a record only if a child type resolved to something else, the host rebuilds by value
fn (f &Facts) resolve_nested(t types.TypeId, scope_id string, ptr bool, follow_alias bool, nested_depth int) types.TypeId {
	// guard against self referencing types
	if nested_depth >= c_resolve_nested_max_depth {
		return t
	}
	key := '${t}|${scope_id}|${ptr}|${follow_alias}'
	if key in f.root().nested_resolved {
		cached := f.root().nested_resolved[key]
		context.@allocator.free(key.str)
		return cached
	}
	if key in f.root().nested_resolving {
		f.root().nested_cut[t] = true
		context.@allocator.free(key.str)
		return t
	}
	resolved := f.resolve_nested_uncached(t, key, scope_id, ptr, follow_alias, nested_depth)
	visited := #[types.TypeId]bool{@allocator: context.@allocator}
	if f.nested_is_resolved(resolved, visited) {
		if key in f.root().nested_resolved {
			// a recursive resolve of the same type stored it already
			f.root().nested_resolved[key] = resolved
		} else {
			f.root().nested_resolved[key.clone(f.allocator)] = resolved
		}
	}
	visited.free()
	context.@allocator.free(key.str)
	return resolved
}

// nested_resolving_done drops `key` from the records a `nested` resolve is building.
fn (f &Facts) nested_resolving_done(key string) {
	for k, _ in f.root().nested_resolving {
		if k == key {
			f.root().nested_resolving.delete(k)
			f.allocator.free(k.str)
			return
		}
	}
}

// nested_is_resolved returns `true` if `t` holds no `TRef`/`Deferred` a `nested` resolve would resolve.
fn (f &Facts) nested_is_resolved(t types.TypeId, visited #[types.TypeId]bool) bool {
	if t in visited || t in f.root().nested_cut {
		return true
	}
	visited[t] = true
	ts := f.types_reg
	rec := ts.get(t)
	match rec.kind {
		.tref, .deferred {
			return false
		}
		.struct_type, .union_type {
			for _, fld in rec.data.st.fields {
				// recursive pointer fields are not walked (`resolve_field_type`)
				if ts.is_ref(fld.tid) {
					frec := ts.get(fld.tid)
					if frec.kind == .tref || frec.kind == .deferred {
						return false
					}
					continue
				}
				if !f.nested_is_resolved(fld.tid, visited) {
					return false
				}
			}
		}
		.fn_type {
			for _, p in rec.data.fnt.params {
				if !f.nested_is_resolved(p.tid, visited) {
					return false
				}
			}
			if rec.data.fnt.return_type != types.c_tid_nothing && !f.nested_is_resolved(rec.data.fnt.return_type, visited) {
				return false
			}
		}
		.array, .option, .result {
			return f.nested_is_resolved(rec.data.wrap.value_type, visited)
		}
		.fixed_array {
			return f.nested_is_resolved(rec.data.fa.value_type, visited)
		}
		.map_type {
			return f.nested_is_resolved(rec.data.mp.key_type, visited) && f.nested_is_resolved(rec.data.mp.value_type, visited)
		}
		.alias_type {
			return f.nested_is_resolved(rec.data.al.value_type, visited)
		}
		else {}
	}
	return true
}

fn (f &Facts) resolve_nested_uncached(t types.TypeId, key string, scope_id string, ptr bool, follow_alias bool, nested_depth int) types.TypeId {
	sub := nested_depth + 1
	ts := f.types_reg
	rec := ts.get(t)
	match rec.kind {
		.struct_type, .union_type {
			f.root().nested_resolving[key.clone(f.allocator)] = t
			fields := []types.TypeField{cap: rec.data.st.fields.len, @allocator: f.types_reg.allocator}
			changed := false
			for _, fld in rec.data.st.fields {
				ft := f.resolve_field_type(fld.tid, scope_id, ptr, follow_alias, sub)
				if ft != fld.tid {
					changed = true
				}
				fields << types.TypeField{
					ident:        fld.ident
					tid:          ft
					default_expr: fld.default_expr
				}
			}
			f.root().nested_resolving_done(key)
			if !changed {
				fields.free()
				return t
			}
			return ts.add(types.TypeRec{
				kind: rec.kind
				refs: rec.refs
				data: types.TypeData{
					st: types.StructData{
						ident:      rec.data.st.ident
						scope_id:   rec.data.st.scope_id
						fields:     fields
						is_foreign: rec.data.st.is_foreign
					}
				}
			})
		}
		.fn_type {
			params := []types.ParamRec{cap: rec.data.fnt.params.len, @allocator: f.types_reg.allocator}
			changed := false
			for _, p in rec.data.fnt.params {
				pt := f.resolve_type_at(p.tid, scope_id, ptr, follow_alias, true, sub)
				if pt != p.tid {
					changed = true
				}
				params << types.ParamRec{
					ident:       p.ident
					tid:         pt
					is_variadic: p.is_variadic
				}
			}
			rt := if rec.data.fnt.return_type != types.c_tid_nothing {
				f.resolve_type_at(rec.data.fnt.return_type, scope_id, ptr, follow_alias, true, sub)
			} else {
				types.c_tid_nothing
			}
			if !changed && rt == rec.data.fnt.return_type {
				params.free()
				return t
			}
			return ts.add_fn_like(t, params, rt, rec.refs)
		}
		.array {
			vt := f.resolve_type_at(rec.data.wrap.value_type, scope_id, ptr, follow_alias, true, sub)
			if vt == rec.data.wrap.value_type {
				return t
			}
			return ts.with_refs(ts.add_array(vt), rec.refs)
		}
		.fixed_array {
			vt := f.resolve_type_at(rec.data.fa.value_type, scope_id, ptr, follow_alias, true, sub)
			if vt == rec.data.fa.value_type {
				return t
			}
			return ts.with_refs(ts.add_fixed_array(vt, rec.data.fa.len, rec.data.fa.len_expr), rec.refs)
		}
		.map_type {
			kt := f.resolve_type_at(rec.data.mp.key_type, scope_id, ptr, follow_alias, true, sub)
			vt := f.resolve_type_at(rec.data.mp.value_type, scope_id, ptr, follow_alias, true, sub)
			if kt == rec.data.mp.key_type && vt == rec.data.mp.value_type {
				return t
			}
			return ts.with_refs(ts.add_map(kt, vt), rec.refs)
		}
		else {
			return t
		}
	}
}

// MemberKind tags what a member access resolved to.
pub enum MemberKind {
	field
	method
}

// MemberInfo is the result of `resolve_member`.
pub struct MemberInfo {
	kind            MemberKind
	type_scope_id   string
	method_scope_id string
	via_alias       bool
}

// scope_id_of returns the scope id the type `tid` owns (where its methods live), or ''.
// (id-threaded port of `facts.v`'s `scope_id_of`).
pub fn (f &Facts) scope_id_of(tid types.TypeId, from_scope string) string {
	ts := f.types_reg
	if ts == nil || tid <= 0 {
		return ''
	}
	if ts.is_ref(tid) {
		base := ts.with_refs(tid, 0)
		brec := ts.get(base)
		if brec.kind == .primitive || brec.kind == .void_type {
			return f.intern('${w.c_global_ident}.${ts.ident(tid)}'@(f.allocator)) // `global.&<prim>`
		}
		return f.scope_id_of(base, from_scope)
	}
	rec := ts.get(tid)
	if rec.kind == .tref || rec.kind == .deferred {
		return f.intern('${rec.data.type_name.scope_id}.${rec.data.type_name.ident}'@(f.allocator))
	}
	builtin_ident := if rec.kind == .array {
		w.c_builtin_array_ident
	} else if rec.kind == .map_type {
		w.c_builtin_map_ident
	} else if rec.kind == .string_type {
		w.c_builtin_string_ident
	} else if rec.kind == .rune_type {
		w.c_builtin_rune_ident
	} else {
		''
	}
	if builtin_ident != '' {
		return f.intern('${w.c_global_ident}.${builtin_ident}'@(f.allocator))
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		return f.intern('${rec.data.st.scope_id}.${rec.data.st.ident}'@(f.allocator))
	}
	if rec.kind == .enum_type {
		return f.intern('${rec.data.en.scope_id}.${rec.data.en.ident}'@(f.allocator))
	}
	if rec.kind == .primitive {
		return f.intern('${w.c_global_ident}.${types.prim_name(rec.data.prim.prim)}'@(f.allocator))
	}
	if rec.kind == .alias_type {
		ident := rec.data.al.ident
		r := f.find_object(ident, from_scope)
		if r.found() && f.object_at(r.si, r.oi).kind == .type_obj {
			return f.intern('${f.scopes[r.si].name}.${ident}'@(f.allocator))
		}
		// Type isn't directly visible from `from_scope` (e.g. imported under an
		// alias as `mod.Type`). Walk imported module scopes and return the first match.
		for _, m in f.modules {
			mod_scope_id := '${w.c_global_ident}.${m.alias_name}'@(f.allocator)
			mr := f.find_object(ident, mod_scope_id)
			f.allocator.free(mod_scope_id.str)
			if mr.found() && f.object_at(mr.si, mr.oi).kind == .type_obj {
				return f.intern('${f.scopes[mr.si].name}.${ident}'@(f.allocator))
			}
		}
	}
	return ''
}

// type_has_field returns `true` if struct/union `tid` has a field named `member`.
fn (f &Facts) type_has_field(tid types.TypeId, member string) bool {
	ts := f.types_reg
	rec := ts.get(tid)
	if rec.kind == .struct_type || rec.kind == .union_type {
		for _, fld in rec.data.st.fields {
			if fld.ident == member {
				return true
			}
		}
	}
	return false
}

// resolve_member resolves `member` on receiver type `recv_tid`: a field of the type, else a
// method in the type's scope (id-threaded port of `facts.v`'s `resolve_member`).
pub fn (f &Facts) resolve_member(recv_tid types.TypeId, member string, scope_id string) ?MemberInfo {
	if info := f.try_resolve_member_at(recv_tid, member, scope_id, false) {
		return info
	}
	unwrapped := f.resolve_type(recv_tid, scope_id, alias: true)
	if unwrapped != recv_tid {
		if info := f.try_resolve_member_at(unwrapped, member, scope_id, true) {
			return info
		}
	}
	return none
}

// try_resolve_member_at resolves `member` directly in `tid`'s own scope.
fn (f &Facts) try_resolve_member_at(tid types.TypeId, member string, scope_id string, via_alias bool) ?MemberInfo {
	ts := f.types_reg
	if ts.kind_of(tid) == .array {
		ar := f.find_object(w.c_builtin_array_ident, scope_id)
		if ar.found() {
			builtin_scope_id := f.intern('${f.scopes[ar.si].name}.${w.c_builtin_array_ident}'@(f.allocator))
			at := f.object_at(ar.si, ar.oi)
			if at.kind == .type_obj && at.tid > 0 && ts.kind_of(at.tid) == .struct_type && ts.has_field(at.tid, member) {
				return MemberInfo{
					kind:          .field
					type_scope_id: builtin_scope_id
					via_alias:     via_alias
				}
			}
			if f.find_in_scope(member, builtin_scope_id).found() {
				return MemberInfo{
					kind:            .method
					type_scope_id:   builtin_scope_id
					method_scope_id: f.intern('${builtin_scope_id}.${member}'@(f.allocator))
					via_alias:       via_alias
				}
			}
		}
		return none
	}
	base := ts.with_refs(tid, 0)
	type_scope_id := f.scope_id_of(base, scope_id)
	if type_scope_id == '' {
		return none
	}
	if f.type_has_field(base, member) {
		return MemberInfo{
			kind:          .field
			type_scope_id: type_scope_id
			via_alias:     via_alias
		}
	}
	m := f.find_in_scope(member, type_scope_id)
	if m.found() {
		obj := f.object_at(m.si, m.oi)
		if obj.kind == .fn_obj {
			return MemberInfo{
				kind:            .method
				type_scope_id:   type_scope_id
				method_scope_id: f.intern('${type_scope_id}.${member}'@(f.allocator))
				via_alias:       via_alias
			}
		}
	}
	return none
}

// scope_id_of_outside_method returns the scope id of `method` declared on (receiver) type `type_ident`, '' otherwise.
// NOTE: A method on a builtin or `$import` lives at `<declared scope>.<Type>`, not `<type scope>.<Type>`, so we look it up from *call scope* and up
pub fn (f &Facts) scope_id_of_outside_method(call_scope string, type_ident string, method string) string {
	sid := call_scope
	for sid != '' {
		candidate := '${sid}.${type_ident}'@(f.allocator)
		if f.find_in_scope(method, candidate).found() {
			return f.intern(candidate)
		}
		f.allocator.free(candidate.str)
		sid = parent_scope_id(sid)
	}
	for _, m in f.modules {
		candidate := '${w.c_global_ident}.${m.alias_name}.${type_ident}'@(f.allocator)
		if f.find_in_scope(method, candidate).found() {
			return f.intern(candidate)
		}
		f.allocator.free(candidate.str)
	}
	return ''
}

// intern_method_scope_id returns the interned `<candidate>.<method>` and frees the context built `candidate`.
fn (f &Facts) intern_method_scope_id(candidate string, method string) string {
	sid := f.intern('${candidate}.${method}'@(f.allocator))
	context.@allocator.free(candidate.str)
	return sid
}

// scope_id_of_user_array_method returns the scope id of where `method` is declared, '' otherwise.
// NOTE: User methods live at `<scope>.[]Type`. builtin `array` struct methods live at `<scope>.array`.
pub fn (f &Facts) scope_id_of_user_array_method(call_scope string, arr_ident string, method string) string {
	sid := call_scope
	for sid != '' {
		candidate := '${sid}.${arr_ident}'
		if f.find_in_scope(method, candidate).found() {
			return f.intern_method_scope_id(candidate, method)
		}
		context.@allocator.free(candidate.str)
		sid = parent_scope_id(sid)
	}
	for _, m in f.modules {
		candidate := '${w.c_global_ident}.${m.alias_name}.${arr_ident}'
		if f.find_in_scope(method, candidate).found() {
			return f.intern_method_scope_id(candidate, method)
		}
		context.@allocator.free(candidate.str)
	}
	return ''
}

// scope_id_of_user_map_method returns the scope id of where `method` is declared, '' otherwise.
// NOTE: User methods live at `<scope>.#[K]V`. builtin `map` struct methods live at `<scope>.map`.
pub fn (f &Facts) scope_id_of_user_map_method(call_scope string, map_ident string, method string) string {
	sid := call_scope
	for sid != '' {
		candidate := '${sid}.${map_ident}'
		if f.find_in_scope(method, candidate).found() {
			return f.intern_method_scope_id(candidate, method)
		}
		context.@allocator.free(candidate.str)
		sid = parent_scope_id(sid)
	}
	for _, m in f.modules {
		candidate := '${w.c_global_ident}.${m.alias_name}.${map_ident}'
		if f.find_in_scope(method, candidate).found() {
			return f.intern_method_scope_id(candidate, method)
		}
		context.@allocator.free(candidate.str)
	}
	return ''
}

// find_var returns the declared TypeId of variable `ident` from `scope_id`, or -1.
pub fn (f &Facts) find_var(ident string, scope_id string) types.TypeId {
	r := f.find_object(ident, scope_id)
	if !r.found() {
		return -1
	}
	obj := f.object_at(r.si, r.oi)
	if obj.kind != .var_obj {
		return -1
	}
	if obj.tid <= 0 {
		return -1
	}
	return f.object_tid(r, FindConfig{})
}

// object_tid returns the type of the object `r` locates as `find_object` returns it: a variable
// whose type is a `TRef` has the type it references (`config.refs` keeps the `TRef`).
// NOTE: port: `ObjRef` is a location, `object_tid` is the type the host's returned object carries
pub fn (f &Facts) object_tid(r ObjRef, config FindConfig) types.TypeId {
	obj := f.object_at(r.si, r.oi)
	if config.refs || obj.kind != .var_obj || obj.tid <= 0 {
		return obj.tid
	}
	ts := f.types_reg
	rec := ts.get(obj.tid)
	if rec.kind != .tref {
		return obj.tid
	}
	tref_refs := rec.refs
	tr := f.find_object(rec.data.type_name.ident, rec.data.type_name.scope_id, config)
	if !tr.found() {
		panic('(${@code.file}:${@code.line}) unknown find_object TRef: "${rec.data.type_name.ident}" not found from scope "${rec.data.type_name.scope_id}"')
	}
	t := f.object_at(tr.si, tr.oi)
	if t.kind != .var_obj {
		return ts.with_refs(t.tid, ts.refs(t.tid) + tref_refs)
	}
	if config.var_refs {
		t_type := f.object_tid(tr, config)
		return ts.with_refs(t_type, ts.refs(t_type) + tref_refs)
	}
	return obj.tid
}

// find_fn_tid returns the `fn_type` TypeId of fn `ident` from `scope_id`, or -1.
pub fn (f &Facts) find_fn_tid(ident string, scope_id string, config FindConfig) types.TypeId {
	r := f.find_object(ident, scope_id, config)
	if !r.found() {
		return -1
	}
	obj := f.object_at(r.si, r.oi)
	if obj.kind != .fn_obj {
		return -1
	}
	if obj.tid <= 0 {
		return -1
	}
	return obj.tid
}

$load './scope.w'
$load './stats.w'
$load './access_table.w'
$load './reachable.w'
