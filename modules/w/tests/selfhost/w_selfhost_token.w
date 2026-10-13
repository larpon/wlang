$import w
$import w.token

fn main() {
	assert token.lookup_ident_kind('alias') == .key_alias
	assert token.lookup_ident_kind('as') == .key_as
	assert token.lookup_ident_kind('assert') == .key_assert
	assert token.lookup_ident_kind('break') == .key_break
	assert token.lookup_ident_kind('context') == .key_context
	assert token.lookup_ident_kind('continue') == .key_continue
	assert token.lookup_ident_kind('defer') == .key_defer
	assert token.lookup_ident_kind('else') == .key_else
	assert token.lookup_ident_kind('enum') == .key_enum
	assert token.lookup_ident_kind('false') == .key_false
	assert token.lookup_ident_kind('fn') == .key_fn
	assert token.lookup_ident_kind('for') == .key_for
	// assert token.lookup_ident_kind('go') == .key_go
	// assert token.lookup_ident_kind('goto') == .key_goto
	assert token.lookup_ident_kind('if') == .key_if
	// assert token.lookup_ident_kind('implements') == .key_implements
	assert token.lookup_ident_kind('in') == .key_in
	// assert token.lookup_ident_kind('interface') == .key_interface
	assert token.lookup_ident_kind('match') == .key_match
	assert token.lookup_ident_kind('nil') == .key_nil
	assert token.lookup_ident_kind('none') == .key_none
	assert token.lookup_ident_kind('or') == .key_or
	assert token.lookup_ident_kind('pub') == .key_pub
	assert token.lookup_ident_kind('push_context') == .key_push_context
	assert token.lookup_ident_kind('return') == .key_return
	assert token.lookup_ident_kind('spawn') == .key_spawn
	assert token.lookup_ident_kind('struct') == .key_struct
	assert token.lookup_ident_kind('true') == .key_true
	assert token.lookup_ident_kind('type') == .ident
	assert token.lookup_ident_kind('union') == .key_union
	assert token.lookup_ident_kind('unsafe') == .key_unsafe

	assert token.lookup_ident_kind('foo') == .ident
	assert token.lookup_ident_kind('') == .ident
	assert token.lookup_ident_kind('a') == .ident
	assert token.lookup_ident_kind('at') == .ident
	assert token.lookup_ident_kind('is') == .ident
	assert token.lookup_ident_kind('fun') == .ident
	assert token.lookup_ident_kind('type_') == .ident
	assert token.lookup_ident_kind('unions') == .ident
	assert token.lookup_ident_kind('contexts') == .ident
	assert token.lookup_ident_kind('implement') == .ident
	assert token.lookup_ident_kind('push_contexts') == .ident

	ws := token.Kind.whitespace
	assert ws.is_ignorable()
	knl := token.Kind.nl
	assert knl.is_ignorable()
	kcomment := token.Kind.comment
	assert kcomment.is_ignorable()
	kident := token.Kind.ident
	assert !kident.is_ignorable()

	assert token.c_kind_count > int(token.Kind.keywords_end)

	kw := token.Kind.key_fn
	assert kw.is_keyword()
	no_kw := token.Kind.ident
	assert !no_kw.is_keyword()

	kstar := token.Kind.star
	kplus := token.Kind.plus
	keq := token.Kind.eq
	kand := token.Kind.and
	assert int(kstar.precedence()) > int(kplus.precedence())
	assert int(kplus.precedence()) > int(keq.precedence())
	assert int(keq.precedence()) > int(kand.precedence())
	klsbr := token.Kind.lsbr
	kdot := token.Kind.dot
	assert int(klsbr.precedence()) > int(kdot.precedence())
	krcbr := token.Kind.rcbr
	assert krcbr.precedence() == .lowest

	pos := w.Pos{input_id: 0, index: 10, len: 0, col: 3, line: 2}
	t := token.make(.ident, 'hello', pos)
	assert t.kind == .ident
	assert t.lexeme == 'hello'
	assert t.pos.len == 5
	assert t.pos.line == 2
	tp := t.precedence()
	assert tp == .lowest

	e := token.eof()
	assert e.kind == .eof
	et := token.error_token('boom')
	assert et.kind == .error
	assert et.lexeme == 'boom'

	p2 := pos.with_len(7)
	assert p2.len == 7
	assert p2.index == 10
	to := w.Pos{input_id: 0, index: 20, len: 5, col: 1, line: 2}
	ext := pos.extend(to)
	assert ext.len == 15
}
