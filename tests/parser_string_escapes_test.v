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
