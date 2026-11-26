// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w

// Kind is the token kind. Order and values mirror the V implementation.
pub enum Kind as u16 {
	unknown
	error
	eof
	whitespace // ' '
	ident // var_1
	number // 123
	string // 'foo'
	string_interpolation // 'name=${user.name}'
	rune // `A`
	plus // +
	dash // -
	star // *
	slash // /
	mod // %
	xor // ^
	pipe // |
	plus_plus // ++
	dash_dash // --
	and // &&
	or // ||
	not // !
	bit_not // ~
	question // ?
	comma // ,
	semicolon // ;
	colon // :
	arrow // <-
	amp // &
	hash // #
	dollar // $
	at // @
	left_shift // <<
	right_shift // >>
	unsigned_right_shift // >>>
	not_in // !in
	assign // =
	decl_assign // :=
	colon_colon // ::
	plus_assign // +=
	dash_assign // -=
	slash_assign // /=
	star_assign // *=
	xor_assign // ^=
	mod_assign // %=
	or_assign // |=
	and_assign // &=
	right_shift_assign // >>=
	left_shift_assign // <<=
	unsigned_right_shift_assign // >>>=
	boolean_and_assign // &&=
	boolean_or_assign // ||=
	lcbr // {
	rcbr // }
	lpar // (
	rpar // )
	lsbr // [
	rsbr // ]
	eq // ==
	ne // !=
	gt // >
	lt // <
	ge // >=
	le // <=
	comment // // or /* */
	nl // newline
	dot // .
	dot_dot // ..
	ellipsis // ...
	keywords_begin
	key_alias
	key_as
	key_assert
	key_break
	key_chan
	key_continue
	key_defer
	key_else
	key_enum
	key_false
	key_for
	key_fn
	// key_go
	// key_goto
	key_if
	key_in
	// key_interface
	// key_implements
	key_match
	key_nil
	key_none
	key_return
	key_select
	key_struct
	key_true
	// key_type
	key_or
	key_union
	key_pub
	key_context
	key_push_context
	key_unsafe
	key_spawn
	keywords_end
	kind_end
}

pub c_kind_count :: int(Kind.kind_end) + 1

// is_ignorable returns `true` if `k` is one of whitespace, newline, comment
@[inline]
pub fn (k Kind) is_ignorable() bool {
	return k == .whitespace || k == .nl || k == .comment
}

// is_keyword returns `true` if `k` is a keyword kind.
@[inline]
pub fn (k Kind) is_keyword() bool {
	return int(k) > int(Kind.keywords_begin) && int(k) < int(Kind.keywords_end)
}

// is_cmp_operator returns `true` if `k` is a comparison operator kind (`==`, `!=`, `<`, `<=`, `>`, `>=`).
@[inline]
pub fn (k Kind) is_cmp_operator() bool {
	return k in [6]Kind{.eq, .ne, .lt, .le, .gt, .ge}
}

// is_arith_operator returns `true` if `k` is an arithmetic operator kind (`+`, `-`, `*`, `/`, `%`).
@[inline]
pub fn (k Kind) is_arith_operator() bool {
	return k in [5]Kind{.plus, .dash, .star, .slash, .mod}
}

// lookup_ident_kind returns the keyword `Kind` matching `lexeme`, or `Kind.ident`.
pub fn lookup_ident_kind(lexeme string) Kind {
	n :: int(lexeme.len)
	if n < 2 || n > 12 {
		return .ident
	}
	first :: lexeme.str[0]
	match n {
		2 {
			match first {
				`a` {
					if lexeme == 'as' {
						return .key_as
					}
				}
				`f` {
					if lexeme == 'fn' {
						return .key_fn
					}
				}
				`i` {
					// `g` {
					// 	if lexeme == 'go' {
					// 		return .key_go
					// 	}
					// }
					if lexeme == 'if' {
						return .key_if
					} else if lexeme == 'in' {
						return .key_in
					}
				}
				`o` {
					if lexeme == 'or' {
						return .key_or
					}
				}
				else {}
			}
		}
		3 {
			match first {
				`f` {
					if lexeme == 'for' {
						return .key_for
					}
				}
				`n` {
					if lexeme == 'nil' {
						return .key_nil
					}
				}
				`p` {
					if lexeme == 'pub' {
						return .key_pub
					}
				}
				else {}
			}
		}
		4 {
			match first {
				`c` {
					if lexeme == 'chan' {
						return .key_chan
					}
				}
				`e` {
					if lexeme == 'else' {
						return .key_else
					} else if lexeme == 'enum' {
						return .key_enum
					}
				}
				`n` {
					// `g` {
					// 	if lexeme == 'goto' {
					// 		return .key_goto
					// 	}
					// }
					if lexeme == 'none' {
						return .key_none
					}
				}
				`t` {
					if lexeme == 'true' {
						return .key_true
					}
				}
				else {}
			}
		}
		5 {
			match first {
				`a` {
					if lexeme == 'alias' {
						return .key_alias
					}
				}
				`b` {
					if lexeme == 'break' {
						return .key_break
					}
				}
				`d` {
					if lexeme == 'defer' {
						return .key_defer
					}
				}
				`f` {
					if lexeme == 'false' {
						return .key_false
					}
				}
				`m` {
					if lexeme == 'match' {
						return .key_match
					}
				}
				`s` {
					if lexeme == 'spawn' {
						return .key_spawn
					}
				}
				`u` {
					if lexeme == 'union' {
						return .key_union
					}
				}
				else {}
			}
		}
		6 {
			match first {
				`a` {
					if lexeme == 'assert' {
						return .key_assert
					}
				}
				`r` {
					if lexeme == 'return' {
						return .key_return
					}
				}
				`s` {
					if lexeme == 'struct' {
						return .key_struct
					} else if lexeme == 'select' {
						return .key_select
					}
				}
				`u` {
					if lexeme == 'unsafe' {
						return .key_unsafe
					}
				}
				else {}
			}
		}
		7 {
			if first == `c` && lexeme == 'context' {
				return .key_context
			}
		}
		8 {
			if first == `c` && lexeme == 'continue' {
				return .key_continue
			}
		}
		12 {
			// 9 {
			// 	if first == `i` && lexeme == 'interface' {
			// 		return .key_interface
			// 	}
			// }
			// 10 {
			// 	if first == `i` && lexeme == 'implements' {
			// 		return .key_implements
			// 	}
			// }
			if first == `p` && lexeme == 'push_context' {
				return .key_push_context
			}
		}
		else {}
	}
	return .ident
}

// Token is a lexed source code token
pub struct Token {
	kind   Kind
	lexeme string
	pos    w.Pos
}

// make returns a `Token` with `pos.len` set from `lexeme`.
pub fn make(kind Kind, lexeme string, pos w.Pos) Token {
	p := pos
	p.len = int(lexeme.len)
	return Token{
		kind:   kind
		lexeme: lexeme
		pos:    p
	}
}

// free_lexemes frees the lexemes the tokens of `tokens` own: a lexeme is a view into
// source buffer `buf`, except the lexer's `$c` block clones - the ones outside `buf`.
pub fn free_lexemes(tokens []Token, buf []u8, al mem.Allocator) {
	alloc :: __pick_allocator(al, context.@allocator)
	lo :: u64(buf.data)
	hi :: lo + u64(buf.len)
	for t in tokens {
		if t.kind == .string && t.lexeme.len > 0 {
			at :: u64(t.lexeme.str)
			if at < lo || at >= hi {
				alloc.free(t.lexeme.str)
			}
		}
	}
}

// eof returns the end-of-file `Token`.
@[inline]
pub fn eof() Token {
	return Token{kind: .eof}
}

// unknown returns an unknown `Token`.
@[inline]
pub fn unknown() Token {
	return Token{kind: .unknown}
}

// Representation of highest and lowest precedence
pub enum Precedence {
	lowest
	assign // = += -= *= /=
	cond_or // ||
	cond_and // &&
	in_as // in !in
	eq // == !=
	ltgt // > < >= <=
	sum // + - | ^
	product // * / % << >> >>> &
	prefix // -X !X
	postfix // ++ --
	call // func(X) or foo.method(X)
	index // array[index], map[key]
	highest
}

// precedence returns the precedence of the given token `kind`.
pub fn (k Kind) precedence() Precedence {
	if k == .lsbr {
		return .index
	}
	if k == .dot || k == .lpar {
		return .call
	}
	if k == .plus_plus || k == .dash_dash {
		return .postfix
	}
	if k == .star || k == .slash || k == .mod || k == .amp || k == .left_shift || k == .right_shift
		|| k == .unsigned_right_shift || k == .arrow {
		// Shifts bind like `*`, tighter than `|`/`^`/`+`/`-`
		return .product
	}
	if k == .plus || k == .dash || k == .pipe || k == .xor {
		return .sum
	}
	if k == .eq || k == .ne {
		return .eq
	}
	if k == .lt || k == .le || k == .gt || k == .ge {
		return .ltgt
	}
	if k == .assign || k == .plus_assign || k == .dash_assign || k == .star_assign || k == .slash_assign
		|| k == .xor_assign || k == .mod_assign || k == .or_assign || k == .and_assign || k == .left_shift_assign
		|| k == .right_shift_assign || k == .unsigned_right_shift_assign || k == .boolean_and_assign
		|| k == .boolean_or_assign {
		return .assign
	}
	if k == .key_in || k == .not_in {
		return .in_as
	}
	if k == .and {
		return .cond_and
	}
	if k == .or {
		return .cond_or
	}
	return .lowest
}

// precedence returns the token's precedence.
@[inline]
pub fn (t Token) precedence() Precedence {
	return t.kind.precedence()
}

// end_line returns the line number `t` ends on.
pub fn (t Token) end_line() int {
	line := t.pos.line
	for i in 0..int(t.lexeme.len) {
		if t.lexeme.str[i] == `\n` {
			line++
		}
	}
	return line
}
