module parser

import ast

pub fn (mut p Parser) type(bp BindingPower) ast.Type {
	return any_type(mut p, bp)
}

pub fn any_type(mut p Parser, bp BindingPower) ast.Type {
	mut tok := p.cur()
	nud_fn := p.type_nud_lu[tok.kind] or {
		return p.error_type('(${@FILE_LINE}) no (NUD) Type lookup for Kind.${tok.kind} (${tok.lexeme})',
			pos: tok.pos()
		)
	}

	mut left := nud_fn(mut p)
	tok = p.cur()
	for int(p.type_bp_lu[tok.kind]) > int(bp) {
		tok = p.cur()
		led_fn := p.type_led_lu[tok.kind] or {
			$if debug {
				eprintln('${@FILE_LINE}: TODO: warning: no (LED) Type lookup for Kind.${tok.kind}')
			}
			return left
		}

		left = led_fn(mut p, left, p.type_bp_lu[tok.kind])
	}

	return left
}

pub fn symbol_type(mut p Parser) ast.Type {
	return ast.IdentType{}
}
