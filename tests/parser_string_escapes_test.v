import w.asserts

fn test_escape_sequences_are_processed_in_parsed_string_values() {
	// scope_string for StringExpr returns: original_delimiter + processed_value + original_delimiter.
	code_and_result := {
		r'"hello\nworld"':    '"hello\nworld"' // double-quoted: \n -> actual newline
		r'"tab\there"':       '"tab\there"' // \t -> actual tab
		r'"back\\slash"':     '"back\\slash"' // \\ -> actual backslash
		r'"double\"quote"':   '"double"quote"' // \" -> actual double quote, delim preserved
		'"single\\\'quote"':  '"single\'quote"' // \' -> actual single quote
		'"null\\0char"':      '"null\0char"' // \0 -> actual null byte
		r"'hello\nworld'":    "'hello\nworld'" // single-quoted: \n -> actual newline
		r"'tab\there'":       "'tab\there'" // \t -> actual tab
		r"'back\\slash'":     "'back\\slash'" // \\ -> actual backslash
		'\'double\\"quote\'': '\'double"quote\'' // \" -> actual double quote inside single-quoted
		"'single\\'quote'":   "'single'quote'" // \' -> actual single quote, delim preserved
		"'null\\0char'":      "'null\0char'" // \0 -> actual null byte
	}
	asserts.expect_scope_string(code_and_result)!
}

fn test_hex_and_esc_escape_sequences_decode_to_bytes() {
	// `\xHH` decodes 1-2 hex digits to a byte
	code_and_result := {
		r'"\x1b[0m"': '"\x1b[0m"' // \x1b -> ESC byte
		r'"\e[31m"':  '"\x1b[31m"' // \e -> ESC byte
		r'"\x41BC"':  '"ABC"' // \x41 -> 'A' (stops after 2 hex digits, 'B' is literal)
		r'"\x1"':     '"\x01"' // single hex digit is allowed
		r'"\xg"':     '"\\xg"' // no hex digit after \x (backslash should be kept)
		r"'\x1b\e'":  "'\x1b\x1b'" // both forms in one string
	}
	asserts.expect_scope_string(code_and_result)!
}
