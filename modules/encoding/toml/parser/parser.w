// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import encoding.toml.ast
$import encoding.toml.checker
$import encoding.toml.decoder
$import encoding.toml.token
$import encoding.toml.scanner

pub all_formatting :: [4]token.Kind{.whitespace, .tab, .cr, .nl} // formatting tokens, including newlines
pub space_formatting :: [2]token.Kind{.whitespace, .tab} // formatting tokens on a single line
pub keys_and_space_formatting :: [8]token.Kind{
	.whitespace,
	.tab,
	.minus,
	.bare,
	.quoted,
	.boolean,
	.number,
	.underscore,
} // tokens of keys and formatting on a single line

// TokenSet selects one of the token kind sets `all_formatting`, `space_formatting` or `keys_and_space_formatting`.
pub enum TokenSet {
	all_formatting
	space_formatting
	keys_and_space_formatting
}

// has returns `true` if `kind` is in the token kind set `ts`.
pub fn (ts TokenSet) has(kind token.Kind) bool {
	return match ts {
		.all_formatting { kind in all_formatting }
		.space_formatting { kind in space_formatting }
		.keys_and_space_formatting { kind in keys_and_space_formatting }
	}
}

// DottedKey is the parts of a key like `a.b.c`.
pub alias DottedKey = []string

// str returns the dotted key as a string.
pub fn (dk DottedKey) str(a mem.Allocator) string {
	return dk.join('.', a)
}

// Parser contains the state of a TOML parse.
pub struct Parser {
	config    Config
	scanner   &scanner.Scanner
	prev_tok  token.Token
	tok       token.Token
	peek_tok  token.Token
	tokens    []token.Token // to be able to peek more than one token ahead
	skip_next bool
	root_map  &ast.Table // root table of the document
	current   &ast.Table // table the key/value pairs are added to
	ast_root  &ast.Root
}

// Config configures a TOML parser.
pub struct Config {
	scanner       &scanner.Scanner
	run_checks    bool = true
	decode_values bool = true
}

// DottedKeyValue is a dotted key and the value assigned to it.
pub struct DottedKeyValue {
	key   DottedKey
	value ast.Value
}

// PeekResult is a peeked token and the peek index after it.
pub struct PeekResult {
	tok   token.Token
	index int
}

// make returns a `Parser` value.
pub fn make(config Config) Parser {
	return Parser{
		config:   config
		scanner:  config.scanner
		root_map: nil
		current:  nil
		ast_root: &ast.Root{}
	}
}

// init initializes the parser.
pub fn (p &Parser) init() ! {
	root := ast.make_table()
	p.root_map = root.table
	p.current = root.table
	p.tokens << p.scanner.scan()!
	p.next()!
}

fn (p &Parser) run_checker() ! {
	if p.config.run_checks {
		chckr := checker.Checker{
			scanner: p.scanner
		}
		root := p.root_map.to_value()
		chckr.check(&root)!
		for comment in p.ast_root.comments {
			chckr.check_comment(comment)!
		}
	}
}

fn (p &Parser) run_decoder() ! {
	if p.config.decode_values {
		dcoder := decoder.Decoder{
			scanner: p.scanner
		}
		root := p.root_map.to_value()
		dcoder.decode(&root)!
	}
}

// parse starts parsing the input and returns the root of the generated AST.
pub fn (p &Parser) parse() !&ast.Root {
	p.init()!
	p.root_table()!
	p.run_checker()!
	p.run_decoder()!
	p.ast_root.table = p.root_map.to_value()
	return p.ast_root
}

fn (p &Parser) next() ! {
	p.prev_tok = p.tok
	p.tok = p.peek_tok
	if p.tokens.len > 0 {
		p.peek_tok = p.tokens[0]
		p.tokens.delete(0)
		p.peek(1)!
	} else {
		p.peek(1)!
		p.peek_tok = p.tokens[0]
		p.tokens.delete(0)
	}
}

// peek returns the token `n` tokens ahead of the current token.
fn (p &Parser) peek(n int) !token.Token {
	if n < 0 {
		return error('toml.parser.Parser.peek peeking backwards is not supported.')
	}
	if n == 0 {
		return p.peek_tok
	}
	if n <= p.tokens.len {
		return p.tokens[n - 1]
	}
	tok := token.Token{}
	count := n - p.tokens.len
	for tok.kind != .eof && count != 0 {
		tok = p.scanner.scan()!
		p.tokens << tok
		count--
	}
	return tok
}

fn (p &Parser) error_at(prefix string, msg string) string {
	return 'toml.parser.Parser.${prefix} ${msg} in this (excerpt): "...${p.excerpt()}..."'@error
}

// check forwards the parser to the next token if the current token is `check_token`, or returns an error.
fn (p &Parser) check(check_token token.Kind) ! {
	if p.tok.kind == check_token {
		p.next()!
	} else {
		return error(p.error_at('check', 'expected token "${check_token}" but found "${p.tok.kind}"'@temp))
	}
}

// peek_for_correct_line_ending_or_fail checks that the line ends after the current token.
fn (p &Parser) peek_for_correct_line_ending_or_fail() ! {
	// disallow anything else than `[.cr, .nl, .hash, .eof]` after any space formatting
	peeked := p.peek_over(1, .space_formatting)!
	kind := peeked.tok.kind
	if kind != .cr && kind != .nl && kind != .hash && kind != .eof {
		p.next()!
		return error(p.error_at('peek_for_correct_line_ending_or_fail', 'unexpected EOL "${p.tok.kind}" "${p.tok.lit}" expected one of [.cr, .nl, .hash, .eof]'@temp))
	}
}

// check_sign forwards the parser to the next token if the current token is `.minus` or `.plus`, or returns an error.
fn (p &Parser) check_sign() ! {
	if p.tok.kind == .minus || p.tok.kind == .plus {
		p.next()!
	} else {
		return error(p.error_at('check_sign', 'expected one of [.minus, .plus] but found "${p.tok.kind}"'@temp))
	}
}

// ignore_while forwards the parser while the current token is in the token set `tokens`.
fn (p &Parser) ignore_while(tokens TokenSet) {
	for tokens.has(p.tok.kind) {
		p.next() or { return }
	}
}

// ignore_while_peek forwards the parser while the peek token is in the token set `tokens`.
fn (p &Parser) ignore_while_peek(tokens TokenSet) {
	for tokens.has(p.peek_tok.kind) {
		p.next() or { return }
	}
}

// peek_over peeks ahead from index `i` while the peeked token is in the token set `tokens`.
fn (p &Parser) peek_over(i int, tokens TokenSet) !PeekResult {
	peek_tok := p.peek_tok
	peek_i := i
	for tokens.has(peek_tok.kind) {
		peek_tok = p.peek(peek_i)!
		peek_i++
	}
	return PeekResult{
		tok:   peek_tok
		index: peek_i
	}
}

// is_at returns `true` if the current token is `expected_token`.
fn (p &Parser) is_at(expected_token token.Kind) bool {
	return p.tok.kind == expected_token
}

// expect returns an error if the current token is not `expected_token`.
fn (p &Parser) expect(expected_token token.Kind) ! {
	if p.tok.kind != expected_token {
		return error(p.error_at('expect', 'expected token "${expected_token}" but found "${p.tok.kind}"'@temp))
	}
}

// excerpt returns a string of the characters surrounding `Parser.tok.pos`.
fn (p &Parser) excerpt() string {
	return p.scanner.excerpt(p.tok.pos, 10, context.temp_allocator)
}

// dotted_key parses and returns a dotted key like `a.b.c`.
pub fn (p &Parser) dotted_key() !DottedKey {
	dotted_key :DottedKey= []string{}
	key := p.key()!
	p.ignore_while_peek(.space_formatting)
	dotted_key << key.text
	for p.peek_tok.kind == .period {
		p.next()! // .
		p.check(.period)!
		p.ignore_while(.space_formatting)
		next_key := p.key()!
		dotted_key << next_key.text
		p.ignore_while_peek(.space_formatting)
	}
	p.next()!
	return dotted_key
}

// assign assigns `value` to `dotted_key` in `table`, creating the tables of a dotted key on the way.
// Only tables created by dotted keys, or implicitly by table headers, can be extended by dotted keys.
pub fn (p &Parser) assign(table &ast.Table, dotted_key DottedKey, value ast.Value) ! {
	t := table
	for i in 0..dotted_key.len - 1 {
		k := dotted_key[i]
		if k in t.values {
			val := t.values[k]
			if val.kind != .table || val.table.is_explicit || val.table.is_inline {
				return error(p.error_at('assign', 'key `${k}` in `${dotted_key.str(context.temp_allocator)}` is already defined and can not be extended'@temp))
			}
			val.table.is_dotted = true
			t = val.table
		} else {
			new_table := ast.make_table()
			new_table.table.is_dotted = true
			t.values[k] = new_table
			t = new_table.table
		}
	}
	last := dotted_key[dotted_key.len - 1]
	if last in t.values {
		return error(p.error_at('assign', 'key "${dotted_key.str(context.temp_allocator)}" is already initialized with a value'@temp))
	}
	t.values[last] = value
}

// root_table parses the root table of the document.
pub fn (p &Parser) root_table() ! {
	for p.tok.kind != .eof {
		if !p.skip_next {
			p.next()!
		} else {
			p.skip_next = false
		}
		match p.tok.kind {
			.hash {
				p.ast_root.comments << p.comment()
			}
			.whitespace, .tab, .nl, .cr {
				continue
			}
			.bare, .boolean, .quoted, .number, .minus, .underscore {
				dkv := p.dotted_key_value()!
				p.assign(p.current, dkv.key, dkv.value)!
				p.peek_for_correct_line_ending_or_fail()!
			}
			.lsbr {
				p.table_header()!
			}
			.eof {
				return
			}
			else {
				return error(p.error_at('root_table', 'could not parse "${p.tok.kind}" "${p.tok.lit}"'@temp))
			}
		}
	}
}

// table_header parses a table header (`[a.b]`) or an array of tables header (`[[a.b]]`)
// and makes the table it defines the current table.
pub fn (p &Parser) table_header() ! {
	p.check(.lsbr)! // '[' bracket
	// `[ [table]]` is not a valid array of tables
	if p.tok.kind in space_formatting {
		peeked := p.peek_over(1, .space_formatting)!
		if peeked.tok.kind == .lsbr {
			return error(p.error_at('table_header', 'unexpected "${p.tok.kind}" "${p.tok.lit}"'@temp))
		}
	}
	is_array_of_tables := p.tok.kind == .lsbr
	if is_array_of_tables {
		p.check(.lsbr)!
	}
	p.ignore_while(.space_formatting)
	dotted_key := p.dotted_key()!
	p.ignore_while(.space_formatting)
	p.expect(.rsbr)!
	if is_array_of_tables {
		// `]]` can not be separated
		p.next()!
		p.expect(.rsbr)!
	}
	p.peek_for_correct_line_ending_or_fail()!
	if is_array_of_tables {
		p.array_of_tables(dotted_key)!
	} else {
		p.table(dotted_key)!
	}
}

// header_parent returns the table containing the last key of the header key `dotted_key`,
// creating implicit tables on the way. The last entry of arrays of tables is used.
fn (p &Parser) header_parent(dotted_key DottedKey) !&ast.Table {
	t := p.root_map
	for i in 0..dotted_key.len - 1 {
		k := dotted_key[i]
		if k in t.values {
			val := t.values[k]
			if val.kind == .table && !val.table.is_inline {
				t = val.table
			} else if val.kind == .array && val.array.is_table_array {
				t = val.array.values[val.array.values.len - 1].table
			} else {
				return error(p.error_at('header_parent', 'key `${k}` in `${dotted_key.str(context.temp_allocator)}` is not a table that can be extended'@temp))
			}
		} else {
			new_table := ast.make_table()
			t.values[k] = new_table
			t = new_table.table
		}
	}
	return t
}

// table defines the table `dotted_key` (`[a.b]`) and makes it the current table.
pub fn (p &Parser) table(dotted_key DottedKey) ! {
	parent := p.header_parent(dotted_key)!
	last := dotted_key[dotted_key.len - 1]
	if last in parent.values {
		val := parent.values[last]
		// only implicitly created tables can be defined by a header
		if val.kind != .table || val.table.is_explicit || val.table.is_dotted || val.table.is_inline {
			return error(p.error_at('table', 'key `${dotted_key.str(context.temp_allocator)}` is already defined. Unexpected redeclaration'@temp))
		}
		val.table.is_explicit = true
		p.current = val.table
		return
	}
	new_table := ast.make_table()
	new_table.table.is_explicit = true
	parent.values[last] = new_table
	p.current = new_table.table
}

// array_of_tables adds a table to the array of tables `dotted_key` (`[[a.b]]`) and makes it the current table.
pub fn (p &Parser) array_of_tables(dotted_key DottedKey) ! {
	parent := p.header_parent(dotted_key)!
	last := dotted_key[dotted_key.len - 1]
	new_table := ast.make_table()
	new_table.table.is_explicit = true
	if last in parent.values {
		val := parent.values[last]
		if val.kind != .array || !val.array.is_table_array {
			return error(p.error_at('array_of_tables', 'key `${dotted_key.str(context.temp_allocator)}` is already defined and is not an array of tables'@temp))
		}
		val.array.values << new_table
	} else {
		arr := ast.make_array()
		arr.array.is_table_array = true
		arr.array.values << new_table
		parent.values[last] = arr
	}
	p.current = new_table.table
}

// inline_table parses the key/value pairs of an inline table into `tbl`.
pub fn (p &Parser) inline_table(tbl &ast.Table) ! {
	defer {
		tbl.is_inline = true
	}
	previous_token_was_value := false
	expect_key := true
	for p.tok.kind != .eof {
		p.next()!
		if previous_token_was_value {
			p.ignore_while(.space_formatting)
			if p.tok.kind != .rcbr {
				p.expect(.comma)!
			}
			previous_token_was_value = false
		}
		match p.tok.kind {
			.whitespace, .tab {
				continue
			}
			.comma {
				p.ignore_while_peek(.space_formatting)
				// leading and trailing commas and `,,` are not allowed
				if expect_key || p.peek_tok.kind == .comma || p.peek_tok.kind == .rcbr {
					p.next()! // forward to the peek_tok
					return error(p.error_at('inline_table', 'unexpected "${p.tok.kind}" "${p.tok.lit}"'@temp))
				}
				expect_key = true
				continue
			}
			.rcbr {
				return
			}
			.bare, .boolean, .quoted, .number, .minus, .underscore {
				dkv := p.dotted_key_value()!
				p.assign(tbl, dkv.key, dkv.value)!
				previous_token_was_value = true
				expect_key = false
			}
			else {
				return error(p.error_at('inline_table', 'unexpected "${p.tok.kind}" "${p.tok.lit}"'@temp))
			}
		}
	}
	// an inline table not closed before the end of the document
	return error(p.error_at('inline_table', 'unexpected end of inline-table "${p.tok.kind}" "${p.tok.lit}"'@temp))
}

// dotted_key_value parses and returns a (dotted) key and the value assigned to it.
pub fn (p &Parser) dotted_key_value() !DottedKeyValue {
	p.ignore_while(.space_formatting)
	dotted_key := p.dotted_key()!
	p.ignore_while(.space_formatting)
	p.check(.assign)!
	p.ignore_while(.space_formatting)
	value := p.value()!
	return DottedKeyValue{
		key:   dotted_key
		value: value
	}
}

// array parses an array (`[1, 2, 3]`).
pub fn (p &Parser) array() !ast.Value {
	arr := ast.make_array()
	p.expect(.lsbr)! // '[' bracket
	previous_token_was_value := false
	for p.tok.kind != .eof {
		p.next()!
		if previous_token_was_value {
			p.ignore_while(.all_formatting)
			if p.tok.kind != .rsbr && p.tok.kind != .hash {
				p.expect(.comma)!
			}
			previous_token_was_value = false
		} else {
			if p.tok.kind == .comma {
				p.ignore_while_peek(.space_formatting)
				if p.peek_tok.kind == .rsbr {
					return error(p.error_at('array', 'unexpected empty value in array "${p.tok.kind}" "${p.tok.lit}"'@temp))
				}
			}
		}
		p.ignore_while(.all_formatting)
		match p.tok.kind {
			.boolean {
				arr.array.values << p.boolean()!
				previous_token_was_value = true
			}
			.comma {
				p.ignore_while_peek(.space_formatting)
				// trailing commas, `,,` and keys are not allowed
				if p.peek_tok.kind == .comma || p.peek_tok.kind == .bare {
					p.next()! // forward to the peek_tok
					return error(p.error_at('array', 'unexpected "${p.tok.kind}" "${p.tok.lit}"'@temp))
				}
				continue
			}
			.eof {
				return error(p.error_at('array', 'could not parse array. Reached EOF "${p.tok.kind}" "${p.tok.lit}"'@temp))
			}
			.hash {
				p.ast_root.comments << p.comment()
			}
			.lcbr {
				p.ignore_while(.space_formatting)
				t := ast.make_table()
				p.inline_table(t.table)!
				arr.array.values << t
				previous_token_was_value = true
			}
			.number {
				arr.array.values << p.number_or_date()!
				previous_token_was_value = true
			}
			.quoted {
				arr.array.values << p.quoted().to_value()
				previous_token_was_value = true
			}
			.lsbr {
				arr.array.values << p.array()!
				previous_token_was_value = true
			}
			.rsbr {
				break
			}
			.bare {
				return error(p.error_at('array', 'unexpected value "${p.tok.lit}". Array values should be quoted (with " or \')'@temp))
			}
			else {
				return error(p.error_at('array', 'unexpected token "${p.tok.kind}" "${p.tok.lit}"'@temp))
			}
		}
	}
	p.expect(.rsbr)! // ']' bracket
	return arr
}

// comment returns the comment of the current token.
pub fn (p &Parser) comment() ast.Comment {
	return ast.Comment{
		text: p.tok.lit
		pos:  p.tok.position()
	}
}

// key parses and returns a key.
pub fn (p &Parser) key() !ast.Key {
	key := ast.Key{}
	if p.tok.kind == .number {
		if p.peek_tok.kind == .minus {
			// a number followed by `-` is a bare key like `34-11`
			lits := p.tok.lit
			pos := p.tok.position()
			for p.peek_tok.kind != .assign && p.peek_tok.kind != .period && p.peek_tok.kind != .rsbr {
				p.next()!
				if p.tok.kind !in space_formatting {
					lits = '${lits}${p.tok.lit}'
				}
			}
			return ast.Key{
				kind: .bare
				text: lits
				pos:  pos
			}
		}
		num := p.number()
		if p.peek_tok.kind == .bare || p.peek_tok.kind == .underscore || p.peek_tok.kind == .minus {
			bare := p.bare()!
			return ast.Key{
				kind: .bare
				text: bare.text
				pos:  bare.pos
			}
		}
		key = ast.Key{
			kind: .number
			text: num.text
			pos:  num.pos
		}
	} else {
		match p.tok.kind {
			.bare, .underscore, .minus {
				bare := p.bare()!
				key = ast.Key{
					kind: .bare
					text: bare.text
					pos:  bare.pos
				}
			}
			.boolean {
				b := p.boolean()!
				key = ast.Key{
					kind: .bool
					text: b.text
					pos:  b.pos
				}
			}
			.quoted {
				key = p.quoted().to_key()
			}
			else {}
		}
	}
	if key.kind == .null {
		return error('toml.parser.Parser.key key expected .bare, .underscore, .number, .quoted or .boolean but got "${p.tok.kind}"'@error)
	}
	if key.kind == .quoted {
		quoted := ast.Quoted{
			text:         key.text
			pos:          key.pos
			is_multiline: key.is_multiline
			quote:        key.quote
		}
		if p.config.run_checks {
			if quoted.is_multiline {
				return error(p.error_at('key', 'multiline string as key is not allowed.'))
			}
			chckr := checker.Checker{
				scanner: p.scanner
			}
			chckr.check_quoted(quoted)!
		}
		if p.config.decode_values {
			decoder.decode_quoted_escapes(&quoted)!
			key.text = quoted.text
		}
	}
	return key
}

// value parses and returns a value.
pub fn (p &Parser) value() !ast.Value {
	if p.tok.kind == .number {
		return p.number_or_date()
	}
	match p.tok.kind {
		.quoted {
			return p.quoted().to_value()
		}
		.boolean {
			return p.boolean()
		}
		.lsbr {
			return p.array()
		}
		.lcbr {
			p.ignore_while(.space_formatting)
			t := ast.make_table()
			p.inline_table(t.table)!
			return t
		}
		else {}
	}
	return error(p.error_at('value', 'value expected .boolean, .quoted, .lsbr, .lcbr or .number got "${p.tok.kind}" "${p.tok.lit}"'@temp))
}

// number_or_date parses and returns a number, date, time or date-time value.
pub fn (p &Parser) number_or_date() !ast.Value {
	// handle 2 or more digit numbers and dates
	if p.peek_tok.kind == .minus || p.peek_tok.kind == .colon {
		return p.date_time()
	}
	num := p.number()
	return ast.Value{
		kind: .number
		text: num.text
		pos:  num.pos
	}
}

// bare parses and returns a bare key.
pub fn (p &Parser) bare() !ast.Bare {
	lits := p.tok.lit
	pos := p.tok.position()
	for p.peek_tok.kind != .assign && p.peek_tok.kind != .period && p.peek_tok.kind != .rsbr && p.peek_tok.kind !in space_formatting {
		p.next()!
		if p.tok.kind == .bare || p.tok.kind == .minus || p.tok.kind == .underscore {
			lits = '${lits}${p.tok.lit}'
			continue
		}
		return error('toml.parser.Parser.bare bare key expected .bare, .minus, or .underscore but got "${p.tok.kind}"'@error)
	}
	return ast.Bare{
		text: lits
		pos:  pos
	}
}

// quoted returns the quoted string of the current token, without quotes.
pub fn (p &Parser) quoted() ast.Quoted {
	// multiline strings start with three quotes and the first newline is trimmed
	lit_len := int(p.tok.lit.len)
	quote := p.tok.lit[0]
	is_multiline := lit_len >= 6 && p.tok.lit[1] == quote && p.tok.lit[2] == quote
	lit := ''
	if is_multiline {
		start := 3
		if lit_len > 6 && p.tok.lit[3] == `\n` {
			start = 4
		}
		lit = p.tok.lit.substr(start, lit_len - 3)
	} else {
		lit = p.tok.lit.substr(1, lit_len - 1)
	}
	return ast.Quoted{
		text:         lit
		pos:          p.tok.position()
		quote:        quote
		is_multiline: is_multiline
	}
}

// boolean parses and returns a boolean value.
pub fn (p &Parser) boolean() !ast.Value {
	if p.tok.lit != 'true' && p.tok.lit != 'false' {
		return error('toml.parser.Parser.boolean expected literal to be either `true` or `false` got "${p.tok.kind}"'@error)
	}
	return ast.Value{
		kind: .bool
		text: p.tok.lit
		pos:  p.tok.position()
	}
}

// number returns the number of the current token.
pub fn (p &Parser) number() ast.Number {
	return ast.Number{
		text: p.tok.lit
		pos:  p.tok.position()
	}
}

// date_time parses and returns a date, time or date-time value.
pub fn (p &Parser) date_time() !ast.Value {
	lit := ''
	pos := p.tok.position()
	if p.peek_tok.kind == .minus {
		date := p.date()!
		lit = date.text
		// look for any THH:MM:SS or <space>HH:MM:SS
		if (p.peek_tok.kind == .bare && (p.peek_tok.lit.starts_with('T') || p.peek_tok.lit.starts_with('t')))
			|| p.peek_tok.kind == .whitespace {
			p.next()! // advance to token with Txx or whitespace special case
			if p.tok.lit.starts_with('T') || p.tok.lit.starts_with('t') {
				lit = '${lit}${p.tok.lit[0].ascii_str()}'
			} else {
				peek := p.peek(0)!
				if peek.kind != .number {
					// a space after a date that is not followed by a time
					return ast.Value{
						kind: .date
						text: lit
						pos:  pos
					}
				}
				lit = '${lit}${p.tok.lit}'
				p.next()!
			}
			time := p.time()!
			return ast.Value{
				kind: .date_time
				text: '${lit}${time.text}'
				pos:  pos
			}
		}
	} else if p.peek_tok.kind == .colon {
		time := p.time()!
		if time.text.contains_any('Zz+-') {
			return error(p.error_at('date_time', 'local time "${time.text}" can not have a time offset'@temp))
		}
		return ast.Value{
			kind: .time
			text: time.text
			pos:  time.pos
		}
	}
	return ast.Value{
		kind: .date
		text: lit
		pos:  pos
	}
}

// date parses and returns a date.
pub fn (p &Parser) date() !ast.Date {
	lit := p.tok.lit
	pos := p.tok.position()
	p.check(.number)!
	lit = '${lit}${p.tok.lit}'
	p.check(.minus)!
	lit = '${lit}${p.tok.lit}'
	p.check(.number)!
	lit = '${lit}${p.tok.lit}'
	p.check(.minus)!
	lit = '${lit}${p.tok.lit}'
	p.expect(.number)!
	return ast.Date{
		text: lit
		pos:  pos
	}
}

// time parses and returns a time.
pub fn (p &Parser) time() !ast.Time {
	lit := p.tok.lit
	pos := p.tok.position()
	if p.is_at(.bare) && (lit.starts_with('T') || lit.starts_with('t')) {
		lit = lit.substr(1, int(lit.len))
		p.next()!
	} else {
		p.check(.number)!
	}
	lit = '${lit}${p.tok.lit}'
	p.check(.colon)!
	lit = '${lit}${p.tok.lit}'
	p.check(.number)!
	lit = '${lit}${p.tok.lit}'
	p.check(.colon)!
	lit = '${lit}${p.tok.lit}'
	p.expect(.number)!
	// milliseconds
	if p.peek_tok.kind == .period {
		p.next()!
		lit = '${lit}${p.tok.lit}' // lit += '.'
		p.check(.period)!
		lit = '${lit}${p.tok.lit}'
		p.expect(.number)!
	}
	last := lit[lit.len - u32(1)]
	if !last.is_digit() {
		return error('toml.parser.Parser.time expected a number as last occurrence in "${lit}" got "${last.ascii_str()}"'@error)
	}
	// time offset
	if p.peek_tok.kind == .minus || p.peek_tok.kind == .plus {
		p.next()!
		lit = '${lit}${p.tok.lit}' // lit += '-'
		p.check_sign()!
		lit = '${lit}${p.tok.lit}'
		p.check(.number)!
		lit = '${lit}${p.tok.lit}'
		p.check(.colon)!
		lit = '${lit}${p.tok.lit}'
		p.expect(.number)!
	} else if p.peek_tok.kind == .bare && (p.peek_tok.lit == 'Z' || p.peek_tok.lit == 'z') {
		p.next()!
		lit = '${lit}${p.tok.lit}'
		p.expect(.bare)!
	}
	return ast.Time{
		text: lit
		pos:  pos
	}
}

// eof returns an `ast.EOF` at the current position.
pub fn (p &Parser) eof() ast.EOF {
	return ast.EOF{
		pos: p.tok.position()
	}
}
