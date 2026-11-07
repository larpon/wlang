// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

pub struct PolyEnv {
	names    []string
	tids     []types.TypeId // type argument, or `poly_value` type of a value parameter
	values   []i64 // value of a value parameter like `$N int`
	is_value []bool
}

fn (c &Cat) new_poly_env() &PolyEnv {
	return &PolyEnv{
		@allocator: c.allocator
		names:      []string{cap: 2, @allocator: c.allocator}
		tids:       []types.TypeId{cap: 2, @allocator: c.allocator}
		values:     []i64{cap: 2, @allocator: c.allocator}
		is_value:   []bool{cap: 2, @allocator: c.allocator}
	}
}

fn (c &Cat) copy_poly_env(env &PolyEnv) &PolyEnv {
	copy := c.new_poly_env()
	for i, param_name in env.names {
		copy.names << param_name
		copy.tids << env.tids[i]
		copy.values << env.values[i]
		copy.is_value << env.is_value[i]
	}
	return copy
}

fn (e &PolyEnv) index_of(name string) int {
	for i, param_name in e.names {
		if param_name == name {
			return i
		}
	}
	return -1
}

pub struct PolyStructInstance {
	template_key string // `<scope>.<Ident>` of the template
	env          &PolyEnv = nil
}

// poly_binding returns type of parameter `ident` in instance being checked, or `none`.
fn (c &Cat) poly_binding(ident string) ?types.TypeId {
	env := c.poly_env
	if env == nil {
		return none
	}
	index := env.index_of(ident)
	if index < 0 || env.is_value[index] {
		return none
	}
	return env.tids[index]
}

// poly_value_binding returns value of value parameter `ident`, or `none`.
fn (c &Cat) poly_value_binding(ident string) ?i64 {
	env := c.poly_env
	if env == nil {
		return none
	}
	index := env.index_of(ident)
	if index < 0 || !env.is_value[index] {
		return none
	}
	return env.values[index]
}

// poly_names returns type parameter names of `fn_data`, declared `.<$T>` ones first, then by first use.
fn (c &Cat) poly_names(fn_data &ast.FnExprData) []string {
	names := []string{cap: 2, @allocator: c.allocator}
	for param in fn_data.poly_params {
		names << param.ident
	}
	for param in fn_data.params {
		c.collect_poly_names(param.tid, names)
	}
	c.collect_poly_names(fn_data.return_tid, names)
	return names
}

fn (c &Cat) collect_poly_names(tid types.TypeId, names []string) {
	if tid <= 0 {
		return
	}
	rec :: c.ts.get(tid)
	match rec.kind {
		.poly_param {
			if rec.data.type_name.ident !in names {
				names << rec.data.type_name.ident
			}
		}
		.array, .option, .result {
			c.collect_poly_names(rec.data.wrap.value_type, names)
		}
		.fixed_array {
			c.collect_poly_names(rec.data.fa.value_type, names)
		}
		.map_type {
			c.collect_poly_names(rec.data.mp.key_type, names)
			c.collect_poly_names(rec.data.mp.value_type, names)
		}
		.fn_type {
			for param in rec.data.fnt.params {
				c.collect_poly_names(param.tid, names)
			}
			c.collect_poly_names(rec.data.fnt.return_type, names)
		}
		.deferred, .tref {
			for poly_arg in rec.data.type_name.poly_args {
				c.collect_poly_names(poly_arg, names)
			}
		}
		else {}
	}
}

// poly_bind binds type parameter `name` to `tid` and checks it against an earlier binding.
fn (c &Cat) poly_bind(env &PolyEnv, name string, tid types.TypeId, fn_name string, arg_index int, pos w.Pos) {
	index := env.index_of(name)
	if index >= 0 {
		if env.is_value[index] {
			c.error('cannot bind value parameter `\$${name}` of "${fn_name}" to type `${c.type_source_name(tid)}`'@error, pos)
			return
		}
		if env.tids[index] <= 0 {
			env.tids[index] = tid
			return
		}
		if !c.is_same_type(env.tids[index], tid) {
			arg_type_name := c.type_name(tid)
			prev_type_name := c.type_name(env.tids[index])
			if arg_type_name == prev_type_name {
				arg_type_name = c.ts.fqi(tid) or { arg_type_name }
				prev_type_name = c.ts.fqi(env.tids[index]) or { prev_type_name }
			}
			c.error('cannot bind type parameter `\$${name}` of "${fn_name}": argument ${arg_index} is `${arg_type_name}` but another argument is already using `\$${name}` as `${prev_type_name}`'@error, pos)
		}
		return
	}
	env.names << name
	env.tids << tid
	env.values << 0
	env.is_value << false
}

// poly_bind_value binds value parameter `name` to `value` of `poly_value` type `tid` and checks it against an
// earlier binding.
fn (c &Cat) poly_bind_value(env &PolyEnv, name string, value i64, tid types.TypeId, fn_name string, arg_index int, pos w.Pos) {
	index := env.index_of(name)
	if index >= 0 {
		if !env.is_value[index] {
			c.error('cannot bind type parameter `\$${name}` of "${fn_name}" to value `${value}`'@error, pos)
		} else if env.values[index] != value {
			c.error('cannot bind value parameter `\$${name}` of "${fn_name}": argument ${arg_index} has `${value}` but another argument is already using `\$${name}` as `${env.values[index]}`'@error, pos)
		}
		return
	}
	env.names << name
	env.tids << tid
	env.values << value
	env.is_value << true
}

// poly_value_of returns value of compile time value argument `poly_arg` (a `poly_value` type) evaluated in
// `scope_id`, or `none` after an error.
fn (c &Cat) poly_value_of(poly_arg types.TypeId, unit &Unit, scope_id string, pos w.Pos) ?i64 {
	poly :: c.ts.get(poly_arg).data.poly
	if poly.expr == 0 {
		return i64(poly.value)
	}
	value :: c.make_comptime_value_eval(unit, scope_id, ast.ExprId(poly.expr), false) or {
		c.error('value argument is not a compile time constant: ${err.msg()}'@error, pos)
		return none
	}
	if value.kind != .int {
		c.error('value argument is not a compile time integer'@error, pos)
		return none
	}
	return value.int_value
}

// poly_len_param returns value parameter of `fn_data` that is length of fixed-size array type `tid`, like `N` of
// `[N]int`, or `''`.
fn (c &Cat) poly_len_param(template_ast &ast.Ast, fn_data &ast.FnExprData, tid types.TypeId) string {
	rec :: c.ts.get(tid)
	if rec.kind != .fixed_array || rec.data.fa.len_expr == 0 {
		return ''
	}
	len_expr :: template_ast.expr(ast.ExprId(rec.data.fa.len_expr))
	if len_expr.kind != .ident || !fn_data.is_value_param(len_expr.data.ident.value) {
		return ''
	}
	return len_expr.data.ident.value
}

// poly_unify binds type parameters in `param` so `param` matches argument type `arg`.
fn (c &Cat) poly_unify(env &PolyEnv, param types.TypeId, arg types.TypeId, fn_name string, arg_index int, pos w.Pos) {
	if param <= 0 || arg <= 0 {
		return
	}
	param_type :: c.ts.get(param)
	if param_type.kind == .poly_param {
		refs := c.type_ref_count(arg) - param_type.refs
		if refs < 0 {
			refs = 0
		}
		c.poly_bind(env, param_type.data.type_name.ident, c.ts.with_refs(arg, refs), fn_name, arg_index, pos)
		return
	}
	arg_tid := c.type_of_unaliased(arg)
	arg_type :: c.ts.get(arg_tid)
	match param_type.kind {
		.array, .option, .result {
			if arg_type.kind == .array || arg_type.kind == .fixed_array {
				c.poly_unify(env, param_type.data.wrap.value_type, c.type_of_elem(c.ts.with_refs(arg_tid, 0)), fn_name, arg_index, pos)
			} else if arg_type.kind == param_type.kind {
				c.poly_unify(env, param_type.data.wrap.value_type, arg_type.data.wrap.value_type, fn_name, arg_index, pos)
			}
		}
		.fixed_array {
			if arg_type.kind == .fixed_array {
				c.poly_unify(env, param_type.data.fa.value_type, arg_type.data.fa.value_type, fn_name, arg_index, pos)
			}
		}
		.map_type {
			if arg_type.kind == .map_type {
				c.poly_unify(env, param_type.data.mp.key_type, arg_type.data.mp.key_type, fn_name, arg_index, pos)
				c.poly_unify(env, param_type.data.mp.value_type, arg_type.data.mp.value_type, fn_name, arg_index, pos)
			}
		}
		.fn_type {
			if arg_type.kind == .fn_type {
				for i, fn_param in param_type.data.fnt.params {
					if i < int(arg_type.data.fnt.params.len) {
						c.poly_unify(env, fn_param.tid, arg_type.data.fnt.params[i].tid, fn_name, arg_index, pos)
					}
				}
				c.poly_unify(env, param_type.data.fnt.return_type, arg_type.data.fnt.return_type, fn_name, arg_index, pos)
			}
		}
		.deferred, .tref {
			if param_type.data.type_name.poly_args.len > 0 {
				base :: c.type_of_declaration(arg_tid)
				if base in c.struct_instances {
					inst := c.struct_instances[base]
					for i, poly_arg in param_type.data.type_name.poly_args {
						if i < int(inst.env.tids.len) {
							if c.ts.kind_of(poly_arg) == .poly_param && inst.env.is_value[i] {
								c.poly_bind_value(env, c.ts.get(poly_arg).data.type_name.ident, inst.env.values[i], inst.env.tids[i], fn_name, arg_index, pos)
								continue
							}
							c.poly_unify(env, poly_arg, inst.env.tids[i], fn_name, arg_index, pos)
						}
					}
				}
			}
		}
		else {}
	}
}

// poly_mangle returns instance name of `name` for types in `env`, e.g. `max_int`.
fn (c &Cat) poly_mangle(name string, env &PolyEnv) string {
	out := name
	for i, tid in env.tids {
		part :: if env.is_value[i] { '${env.values[i]}'@(c.allocator) } else { c.poly_mangle_type(tid) }
		out = '${out}_${part}'@(c.allocator)
	}
	return c.facts.intern_copy(out)
}

// poly_mangle_type returns name of `tid` spelled as identifier part.
fn (c &Cat) poly_mangle_type(tid types.TypeId) string {
	name :: c.type_name(tid)
	buf := []u8{cap: int(name.len) + 4, @allocator: c.allocator}
	for i := u32(0); i < name.len; i++ {
		char_code := name[i]
		if (char_code >= `a` && char_code <= `z`) || (char_code >= `A` && char_code <= `Z`)
			|| (char_code >= `0` && char_code <= `9`) || char_code == `_` {
			buf << char_code
		} else if char_code == `&` {
			buf << `r`
		} else if char_code == `[` {
			buf << `a`
		} else if char_code == `#` {
			buf << `m`
		}
	}
	return string{
		str: buf.data
		len: u32(buf.len)
	}
}

// poly_env_key returns types and values of `env` as cache key part.
fn (c &Cat) poly_env_key(env &PolyEnv) string {
	out := '<'
	for i, tid in env.tids {
		part :: if env.is_value[i] {
			'${env.values[i]}'@(c.allocator)
		} else {
			// NOTE: `fqi` omits references of type
			'${'&'.repeat(c.type_ref_count(tid), c.allocator)}${c.ts.fqi(tid) or { c.type_name(tid) }}'@(c.allocator)
		}
		out = '${out}${part},'@(c.allocator)
	}
	return '${out}>'@(c.allocator)
}

// poly_call binds type parameters of call `id` to template fn `sym`, renames callee to fn instance and
// returns fn type of instance.
fn (c &Cat) poly_call(id ast.ExprId, sym Sym) types.TypeId {
	return c.poly_call_env(id, sym, c.new_poly_env(), 0)
}

// poly_call_env is `poly_call` with known bindings in `env`, like those of a receiver.
// `first_arg_index` is index of first argument to bind parameters from.
fn (c &Cat) poly_call_env(id ast.ExprId, sym Sym, env &PolyEnv, first_arg_index int) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	call :: e.data.call
	template_ast := sym.unit.code_ast
	fn_data := template_ast.fn_data(template_ast.expr(sym.expr))
	names :: c.poly_names(fn_data)
	// explicit type arguments `.<T>`
	param_index := 0
	for poly_arg in call.poly_args {
		for param_index < int(names.len) && env.index_of(names[param_index]) >= 0 {
			param_index++
		}
		if param_index >= int(names.len) {
			c.error('too many type arguments for polymorphic function "${fn_data.value}": got ${call.poly_args.len}, it has ${names.len} type parameter(s)'@error, e.pos)
			return 0
		}
		name := names[param_index]
		is_value_arg :: c.ts.kind_of(poly_arg) == .poly_value
		if fn_data.is_value_param(name) != is_value_arg {
			expected :: if is_value_arg { 'a type' } else { 'a compile time value' }
			c.error('type argument ${param_index + 1} of polymorphic function "${fn_data.value}" must be ${expected} for `\$${name}`'@error, e.pos)
			return 0
		}
		if is_value_arg {
			value := c.poly_value_of(poly_arg, c.fn_ctx.unit, c.cur_scope(), e.pos) or { return 0 }
			c.poly_bind_value(env, name, value, poly_arg, fn_data.value, 0, e.pos)
		} else {
			c.poly_bind(env, name, c.type_resolve(poly_arg, c.cur_scope(), e.pos), fn_data.value, 0, e.pos)
		}
		param_index++
	}
	// bindings from arguments
	for i, param in fn_data.params {
		arg_index :: i - (if fn_data.is_method { 1 } else { 0 }) + first_arg_index
		if fn_data.is_method && i == 0 {
			continue
		}
		if arg_index >= int(call.exprs.len) || arg_index < 0 {
			break
		}
		len_param := c.poly_len_param(template_ast, fn_data, param.tid)
		if !c.is_poly_type(param.tid) && len_param == '' {
			continue
		}
		arg_id := call.exprs[arg_index]
		arg :: a.expr(arg_id)
		if arg.kind == .ident && c.find_local(arg.data.ident.value) < 0
			&& !c.has_top(c.unit_of_scope(arg.data.ident.scope_id), arg.data.ident.value)
			&& !c.facts.is_module_ident(arg.data.ident.value, arg.data.ident.scope_id) {
			c.error('cannot infer type of argument ${arg_index + 1} in call to polymorphic function "${fn_data.value}": `${arg.data.ident.value}` does not resolve to a type'@error, e.pos)
			return 0
		}
		if param.is_variadic {
			for j := arg_index; j < int(call.exprs.len); j++ {
				variadic_tid := c.to_concrete_type(call.exprs[j], c.check_expr(call.exprs[j], 0))
				c.poly_unify(env, c.poly_elem_type(param.tid), variadic_tid, fn_data.value, j + 1, e.pos)
			}
			continue
		}
		arg_tid := c.to_concrete_type(arg_id, c.check_expr(arg_id, 0))
		if len_param != '' {
			arg_type :: c.ts.get(c.type_of_unaliased(arg_tid))
			if arg_type.kind == .fixed_array {
				// length of `[N]T` binds value parameter `N`
				len_type := c.ts.add(types.TypeRec{
					kind: .poly_value
					data: types.TypeData{poly: types.PolyValueData{value: arg_type.data.fa.len}}
				})
				c.poly_bind_value(env, len_param, arg_type.data.fa.len, len_type, fn_data.value, arg_index + 1, e.pos)
			}
		}
		c.poly_unify(env, param.tid, arg_tid, fn_data.value, arg_index + 1, e.pos)
	}
	for name in names {
		i :: env.index_of(name)
		if i < 0 || (!env.is_value[i] && env.tids[i] <= 0) {
			c.error('cannot infer the type parameter `\$${name}` of "${fn_data.value}", use `${fn_data.value}.<T>(...)`'@error, e.pos)
			return 0
		}
	}
	inst :: c.instantiate_fn(sym, env, e.pos) or { return 0 }
	callee :: a.expr(call.left)
	if callee.kind == .ident || callee.kind == .member {
		callee_ref := a.expr_ref(call.left)
		callee_ref.data.ident.value = facts.last_scope_segment(inst.key)
	}
	call_ref := a.expr_ref(id)
	call_ref.data.call.poly_args = []types.TypeId{}
	c.set_type(call.left, inst.tid)
	return inst.tid
}

// poly_elem_type returns element type of variadic parameter type `tid`, which can be polymorphic.
fn (c &Cat) poly_elem_type(tid types.TypeId) types.TypeId {
	rec :: c.ts.get(tid)
	return match rec.kind {
		.array, .option, .result { rec.data.wrap.value_type }
		.fixed_array { rec.data.fa.value_type }
		else { tid }
	}
}

// instantiate_fn returns instance symbol of template fn `sym` for `env`, or `none`.
fn (c &Cat) instantiate_fn(sym Sym, env &PolyEnv, pos w.Pos) ?Sym {
	return c.instantiate_fn_or_method(sym, env, pos, true)
}

// instantiate_fn_or_method is `instantiate_fn`, a method instance gets a mangled name if `mangle_method_name`.
// NOTE: methods with own type parameters have one instance per binding on same receiver.
fn (c &Cat) instantiate_fn_or_method(sym Sym, env &PolyEnv, pos w.Pos, mangle_method_name bool) ?Sym {
	key :: '${sym.key}${c.poly_env_key(env)}'@(c.allocator)
	if key in c.fn_instances {
		inst := c.fn_instances[key]
		c.use_decl(inst)
		return inst
	}
	instance_count :: c.template_instances[sym.key] + 1
	c.template_instances[sym.key] = instance_count
	if instance_count > 512 {
		c.error('polymorphic function "${sym.key}" exceeded 512 instantiations, it is likely instantiating itself. For example via `fn x(a \$T) { x([a]) }`'@error, pos)
		return none
	}
	for i, arg_tid in env.tids {
		if !env.is_value[i] && c.type_ref_count(arg_tid) >= 255 {
			template_fn := sym.unit.code_ast.fn_data(sym.unit.code_ast.expr(sym.expr))
			c.error('cannot infer type of argument 1 in call to polymorphic function "${template_fn.value}": `${c.type_source_name(c.ts.with_refs(arg_tid, 0))}` is already at the maximum reference depth of 255 `&`, it is likely instantiating itself. For example via `fn x(a \$T) { x(&a) }`'@error, pos)
			return none
		}
	}
	unit := sym.unit
	a := unit.code_ast
	template_fn :: a.fn_data(a.expr(sym.expr))
	if template_fn.modify_body != ast.c_nothing {
		if msg := c.run_modify(unit, template_fn.modify_body, template_fn.scope_id, env) {
			c.error('`\$modify` of polymorphic function "${sym.key}" rejected type input: ${msg}'@error, pos)
			return none
		}
	}
	sid := a.copy_stmt(sym.stmt)
	st :: a.stmt(sid)
	fn_id := st.data.decl.value
	fn_data := a.fn_data(a.expr(fn_id))
	a.delete_stmt(fn_data.modify_body) // `$modify` of template was run for this instance - it is not needed anymore
	fn_data.modify_body = ast.c_nothing
	name := c.poly_mangle(fn_data.value, env)
	if !fn_data.is_method || mangle_method_name {
		// types with equal names from different modules mangle alike
		base_name :: name
		suffix := 1
		for (name in unit.syms) || (c.method_key(facts.parent_scope_id(ast.fn_scope_id(c.ts, fn_data)), name) in c.methods) {
			suffix++
			name = c.facts.intern('${base_name}_${suffix}'@(c.facts.allocator))
		}
		fn_data.value = name
		a.stmt_ref(sid).data.decl.ident = name
	}
	fn_data.poly_params = []ast.PolyParamDecl{}
	saved :: c.poly_env
	c.poly_env = env
	tid :: c.fn_type(unit, fn_data, st.pos)
	c.poly_env = saved
	inst_key := ast.fn_scope_id(c.ts, fn_data)
	// copy gets own scopes, its locals do not mix with locals of other instances
	c.rescope_fn(a, fn_id, sym.key, inst_key)
	inst := Sym{
		kind:          .function
		tid:           tid
		unit:          unit
		stmt:          sid
		expr:          fn_id
		decl_scope_id: fn_data.scope_id
		key:           inst_key
		is_pub:        sym.is_pub
		pos:           st.pos
	}
	c.fn_instances[key] = inst
	c.instance_envs[inst_key] = env
	if fn_data.is_method {
		inst_method_key :: c.method_key(facts.parent_scope_id(inst_key), fn_data.value)
		c.methods[inst_method_key] = inst
		c.insert_object(facts.parent_scope_id(inst_key), facts.ObjectRec{kind: .fn_obj, ident: fn_data.value, tid: tid})
	} else {
		unit.syms[name] = inst
		c.insert_object(fn_data.scope_id, facts.ObjectRec{kind: .fn_obj, ident: name, tid: tid})
	}
	a.body << sid
	if a == c.program.code_ast {
		c.added_fns[int(sid)] = true
	}
	c.use_decl(inst)
	return inst
}

// run_modify runs `$modify` block `body` of fn template for bindings in `env`.
// It returns `$error` message if block rejects them, or `none`.
fn (c &Cat) run_modify(unit &Unit, body ast.StmtId, scope_id string, env &PolyEnv) ?string {
	saved_ctx :: c.fn_ctx
	saved_env :: c.poly_env
	c.fn_ctx = c.make_fn_ctx(unit, '', saved_ctx.key, 0)
	c.poly_env = env
	c.modify_msg = ''
	is_accepted :: c.is_modify_block_accepted(unit, body, scope_id)
	c.fn_ctx = saved_ctx
	c.poly_env = saved_env
	if is_accepted {
		return none
	}
	return c.modify_msg
}

// is_modify_block_accepted runs statements of `$modify` block `sid`, returns `false` if one returns `false`.
fn (c &Cat) is_modify_block_accepted(unit &Unit, sid ast.StmtId, scope_id string) bool {
	a := unit.code_ast
	for body_sid in a.stmt(sid).data.block.body {
		st :: a.stmt(body_sid)
		match st.kind {
			.decl {
				decl :: st.data.decl
				c.fn_ctx.locals << Local{
					ident:          decl.ident
					comptime_value: decl.value
					pos:            st.pos
				}
			}
			.comptime_stmt {
				comptime_data :: st.data.ct
				if comptime_data.ct_ident != .error {
					// only `$error` runs, others accept bindings
					return true
				}
				c.modify_msg = c.comptime_string(unit, scope_id, a.stmt(comptime_data.stmt_body).data.es.expr) or { '' }
			}
			.return_stmt {
				value :: c.make_comptime_value_eval(unit, scope_id, st.data.es.expr, false) or {
					c.modify_eval_error(err.msg(), a.expr(st.data.es.expr).pos)
					return true
				}
				return value.kind != .bool || value.bool_value
			}
			.expr_stmt {
				expr :: a.expr(st.data.es.expr)
				if expr.kind == .if_expr {
					if_data := expr.data.if
					branch := c.modify_taken_branch(unit, if_data, scope_id)
					if branch != ast.c_nothing && !c.is_modify_block_accepted(unit, branch, scope_id) {
						return false
					}
				}
			}
			else {
				c.error('`\$modify` supports declarations, `if`, `return` and `\$error`, not `${st.kind}`'@error, st.pos)
				return true
			}
		}
	}
	return true
}

// modify_eval_error errors on expressions of `$modify` blocks that can not be evaluated at compile time.
fn (c &Cat) modify_eval_error(msg string, pos w.Pos) {
	c.error('`\$modify` can not evaluate this at compile time: ${msg}'@error, pos)
}

// modify_taken_branch returns block of taken `if` branch, or `c_nothing`.
fn (c &Cat) modify_taken_branch(unit &Unit, if_data ast.IfExprData, scope_id string) ast.StmtId {
	a := unit.code_ast
	cond_value := c.make_comptime_value_eval(unit, scope_id, if_data.cond, false) or {
		c.modify_eval_error(err.msg(), a.expr(if_data.cond).pos)
		return ast.c_nothing
	}
	if cond_value.kind == .bool && cond_value.bool_value {
		return if_data.body
	}
	for elseif in if_data.elseif {
		elseif_value := c.make_comptime_value_eval(unit, scope_id, elseif.cond, false) or {
			c.modify_eval_error(err.msg(), a.expr(elseif.cond).pos)
			return ast.c_nothing
		}
		if elseif_value.kind == .bool && elseif_value.bool_value {
			return elseif.body
		}
	}
	return if_data.else_id
}

// poly_type_instance returns struct type baked from template `sym` for type arguments of `type_data`, or 0.
fn (c &Cat) poly_type_instance(sym Sym, type_data types.TypeNameData, from string, pos w.Pos) types.TypeId {
	unit := sym.unit
	a := unit.code_ast
	struct_decl :: a.struct_decl_data(a.stmt(sym.stmt))
	if type_data.poly_args.len != struct_decl.poly_params.len {
		c.error('`${struct_decl.ident}` expects ${struct_decl.poly_params.len} type argument(s), got ${type_data.poly_args.len}'@error, pos)
		return 0
	}
	env := c.new_poly_env()
	for i, poly_param in struct_decl.poly_params {
		poly_arg := type_data.poly_args[i]
		poly_arg_type :: c.ts.get(poly_arg)
		if poly_param.is_value {
			value := i64(0)
			if poly_arg_type.kind == .poly_value {
				value = c.poly_value_of(poly_arg, c.unit_of_scope(from), from, pos) or { return 0 }
			} else if poly_arg_type.kind == .poly_param {
				// an unbound `N` of a template has no instance
				value = c.poly_value_binding(poly_arg_type.data.type_name.ident) or { return 0 }
			} else {
				c.error('`${struct_decl.ident}` expects a compile time value for `\$${poly_param.ident}`, got type `${c.type_source_name(poly_arg)}`'@error, pos)
				return 0
			}
			env.names << poly_param.ident
			env.tids << poly_arg
			env.values << value
			env.is_value << true
			continue
		}
		if poly_arg_type.kind == .poly_value {
			c.error('`${struct_decl.ident}` expects a type for `\$${poly_param.ident}`, got a compile time value'@error, pos)
			return 0
		}
		arg_tid := c.type_resolve(poly_arg, from, pos)
		if arg_tid <= 0 || c.ts.is_unresolved(arg_tid) {
			return 0
		}
		env.names << poly_param.ident
		env.tids << arg_tid
		env.values << 0
		env.is_value << false
	}
	template_key :: '${struct_decl.scope_id}.${struct_decl.ident}'@(c.allocator)
	key :: '${template_key}${c.poly_env_key(env)}'@(c.allocator)
	if key in c.type_instances {
		return c.type_instances[key]
	}
	name := c.poly_mangle(struct_decl.ident, env)
	base_ident :: name
	suffix := 1
	for (name in unit.syms) {
		suffix++
		name = c.facts.intern('${base_ident}_${suffix}'@(c.facts.allocator))
	}
	sid := a.copy_stmt(sym.stmt)
	inst_decl := a.struct_decl_data(a.stmt(sid))
	inst_decl.ident = name
	inst_decl.poly_params = []ast.PolyParamDecl{}
	tid := c.ts.add(types.TypeRec{
		kind: if inst_decl.is_union { .union_type } else { .struct_type }
		data: types.TypeData{
			st: types.StructData{
				ident:      name
				scope_id:   inst_decl.scope_id
				is_foreign: inst_decl.attributes.has(w.c_attr_foreign)
			}
		}
	})
	c.type_instances[key] = tid
	c.struct_instances[tid] = PolyStructInstance{
		template_key: template_key
		env:          env
	}
	c.insert_object(inst_decl.scope_id, facts.ObjectRec{kind: .type_obj, ident: name, tid: tid})
	c.type_register_declared(tid)
	unit.syms[name] = Sym{
		kind:          .type_decl
		tid:           tid
		unit:          unit
		stmt:          sid
		decl_scope_id: inst_decl.scope_id
		is_pub:        sym.is_pub
		pos:           sym.pos
	}
	saved :: c.poly_env
	c.poly_env = env
	fields := []types.TypeField{cap: int(inst_decl.struct_fields.len), @allocator: c.ts.allocator}
	for i, field in inst_decl.struct_fields {
		field_tid :: c.type_resolve(field.tid, inst_decl.scope_id, field.pos)
		inst_decl.struct_fields[i].tid = field_tid
		fields << types.TypeField{
			ident:        field.ident
			tid:          field_tid
			default_expr: field.default_id
		}
	}
	c.poly_env = saved
	rec := c.ts.get(tid)
	rec.data.st.fields = fields
	c.ts.set(tid, rec)
	c.refresh_ref_copies()
	a.body << sid
	return tid
}

// poly_method_for returns instance symbol of template method `name` for receiver `recv`, or `none`.
// Template methods are methods of struct templates and methods with a `$T` receiver.
fn (c &Cat) poly_method_for(recv types.TypeId, name string) ?Sym {
	base := c.type_of_declaration(c.type_of_unaliased(recv))
	if base in c.struct_instances {
		inst := c.struct_instances[base]
		template_method_key := '${inst.template_key}.${name}'@(c.allocator)
		if template_method_key in c.poly_methods {
			return c.instantiate_method(c.poly_methods[template_method_key], c.copy_poly_env(inst.env), base)
		}
	}
	if c.ts.kind_of(base) == .array {
		elem_base :: c.type_of_declaration(c.type_of_unaliased(c.type_of_elem(base)))
		if elem_base in c.struct_instances {
			inst :: c.struct_instances[elem_base]
			template_method_key :: '[]${inst.template_key}.${name}'@(c.allocator)
			if template_method_key in c.poly_methods {
				return c.instantiate_method(c.poly_methods[template_method_key], c.copy_poly_env(inst.env), base)
			}
		}
	}
	if name in c.poly_recv_methods {
		method := c.poly_recv_methods[name]
		template_ast := method.unit.code_ast
		fn_data :: template_ast.fn_data(template_ast.expr(method.expr))
		recv_type :: c.ts.get(fn_data.params[0].tid)
		if recv_type.kind == .poly_param {
			env := c.new_poly_env()
			env.names << recv_type.data.type_name.ident
			env.tids << base
			env.values << 0
			env.is_value << false
			return c.instantiate_method(method, env, base)
		}
	}
	return none
}

// instantiate_method returns instance symbol of template method `method` for `env`, or `none`.
fn (c &Cat) instantiate_method(method Sym, env &PolyEnv, recv types.TypeId) ?Sym {
	template_ast := method.unit.code_ast
	fn_data := template_ast.fn_data(template_ast.expr(method.expr))
	names :: c.poly_names(fn_data)
	for name in names {
		if env.index_of(name) < 0 {
			// method has own type parameters, they bind per call
			poly_method := method
			poly_method.is_poly = true
			poly_method.tid = 0
			poly_method.receiver_poly_env = env
			return poly_method
		}
	}
	return c.instantiate_fn_or_method(method, env, method.pos, false)
}

// poly_method_call binds remaining type parameters of template method `method` for call `id`, returns fn type
// of instance.
fn (c &Cat) poly_method_call(id ast.ExprId, method Sym, recv types.TypeId) types.TypeId {
	// the cached method contains receiver bindings of all calls, own type parameters bind per call
	env := if method.receiver_poly_env != nil { c.copy_poly_env(method.receiver_poly_env) } else { c.new_poly_env() }
	// a `$T` receiver like `fn (r &$T) f()` binds from `recv`
	fn_data :: method.unit.code_ast.fn_data(method.unit.code_ast.expr(method.expr))
	if fn_data.params.len > 0 && recv > 0 && c.is_poly_type(fn_data.params[0].tid) {
		c.poly_unify(env, fn_data.params[0].tid, recv, fn_data.value, 0, c.fn_ctx.unit.code_ast.expr(id).pos)
	}
	return c.poly_call_env(id, method, env, 0)
}

// rescope_fn moves all scope ids below `from` in template copy `fn_id` below `to`.
fn (c &Cat) rescope_fn(a &ast.Ast, fn_id ast.ExprId, from string, to string) {
	if from == to {
		return
	}
	rescope := Rescope{
		from: from
		to:   to
	}
	fn_data :: a.fn_data(a.expr(fn_id))
	c.rescope_stmt(a, fn_data.body, rescope)
}

// Rescope moves scope ids below `from` below `to`.
struct Rescope {
	from string
	to   string
}

// rescoped_scope returns `scope_id` with prefix `from` replaced by `to`.
fn (c &Cat) rescoped_scope(scope_id string, rescope Rescope) string {
	if !scope_id.starts_with(rescope.from) || (scope_id.len > rescope.from.len && scope_id[rescope.from.len] != `.`) {
		return scope_id
	}
	return c.facts.intern('${rescope.to}${w.str_view(scope_id, int(rescope.from.len), int(scope_id.len))}'@(c.facts.allocator))
}

fn (c &Cat) rescope_stmt(a &ast.Ast, sid ast.StmtId, rescope Rescope) {
	if sid == ast.c_nothing {
		return
	}
	st := a.stmt_ref(sid)
	match st.kind {
		.block {
			st.data.block.scope_id = c.rescoped_scope(st.data.block.scope_id, rescope)
		}
		.decl {
			st.data.decl.scope_id = c.rescoped_scope(st.data.decl.scope_id, rescope)
		}
		.comptime_stmt {
			st.data.ct.scope_id = c.rescoped_scope(st.data.ct.scope_id, rescope)
		}
		.assert_stmt {
			st.data.es.scope_id = c.rescoped_scope(st.data.es.scope_id, rescope)
		}
		.break_stmt, .continue_stmt {
			st.data.scoperef.scope_id = c.rescoped_scope(st.data.scoperef.scope_id, rescope)
		}
		.error_stmt, .print_stmt, .expr_stmt, .for_stmt, .return_stmt, .struct_decl, .enum_decl, .alias_decl, .semicolon, .c_block, .import_stmt, .context_push, .defer_stmt, .mark {}
	}
	for child_id in a.stmt_exprs(sid, c.allocator) {
		c.rescope_expr(a, child_id, rescope)
	}
	for child_sid in a.stmt_stmts(sid, c.allocator) {
		c.rescope_stmt(a, child_sid, rescope)
	}
}

fn (c &Cat) rescope_expr(a &ast.Ast, id ast.ExprId, rescope Rescope) {
	if id == ast.c_nothing {
		return
	}
	e := a.expr_ref(id)
	match e.kind {
		.ident, .member, .enum_value {
			e.data.ident.scope_id = c.rescoped_scope(e.data.ident.scope_id, rescope)
		}
		.call {
			e.data.call.scope_id = c.rescoped_scope(e.data.call.scope_id, rescope)
		}
		.struct_init {
			e.data.struct_ini.origin_scope_id = c.rescoped_scope(e.data.struct_ini.origin_scope_id, rescope)
		}
		.string_inter {
			sinter := a.sinter_data(a.expr(id))
			sinter.scope_id = c.rescoped_scope(sinter.scope_id, rescope)
		}
		.fn_expr {
			fn_data := a.fn_data(a.expr(id))
			fn_data.scope_id = c.rescoped_scope(fn_data.scope_id, rescope)
		}
		.error_expr, .nil_lit, .basic_lit, .array_init, .map_init, .infix, .prefix, .assign, .index, .group, .comptime_expr, .context_expr, .comptime_const, .if_expr, .cast_expr, .mark, .chan_expr {}
	}
	for child_id in a.child_exprs(id, c.allocator) {
		c.rescope_expr(a, child_id, rescope)
	}
	for child_sid in a.child_stmts(id, c.allocator) {
		c.rescope_stmt(a, child_sid, rescope)
	}
}
