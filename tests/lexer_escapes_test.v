import w
import w.asserts
import w.errors
import w.facts as _
import w.lexer
import w.token { Kind }

fn test_token_kind_without_whitespace() {
	code_and_expected := {
		'"\'"':       [Kind.string]
		'\'"\'':      [Kind.string]
		'\'"\'\'"\'': [Kind.string, .string]
		'"\'""\'"':   [Kind.string, .string]
		r'`\``':      [Kind.rune]
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .eof])!
}

fn test_escape_sequence_string_kinds() {
	code_and_expected := {
		r'"hello\nworld"':     [Kind.string] // double-quoted W string
		r'"tab\there"':        [Kind.string]
		r'"back\\slash"':      [Kind.string]
		r'"double\"quote"':    [Kind.string]
		'"single\\\'quote"':   [Kind.string] // W source: "single\'quote"
		'"null\\0char"':       [Kind.string] // W source: "null\0char"
		'"carriage\\rreturn"': [Kind.string] // W source: "carriage\rreturn"
		r"'hello\nworld'":     [Kind.string] // single-quoted W string
		r"'tab\there'":        [Kind.string]
		r"'back\\slash'":      [Kind.string]
		'\'double\\"quote\'':  [Kind.string] // W source: 'double\"quote'
		"'single\\'quote'":    [Kind.string] // W source: 'single\'quote'
		"'null\\0char'":       [Kind.string] // W source: 'null\0char'
		"'carriage\\rreturn'": [Kind.string] // W source: 'carriage\rreturn'
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .eof])!
}

fn test_escape_sequence_raw_lexemes() {
	// The lexer must preserve raw escape sequences in the lexeme exactly as written in source.
	// Escape processing happens in the parser.
	code_and_expected := {
		r'"hello\nworld"':    r'"hello\nworld"' // double-quoted W string
		r'"tab\there"':       r'"tab\there"'
		r'"back\\slash"':     r'"back\\slash"'
		r'"double\"quote"':   r'"double\"quote"'
		'"single\\\'quote"':  '"single\\\'quote"' // W source and lexeme: "single\'quote"
		'"null\\0char"':      '"null\\0char"' // W source and lexeme: "null\0char"
		r"'hello\nworld'":    r"'hello\nworld'" // single-quoted W string
		r"'tab\there'":       r"'tab\there'"
		r"'back\\slash'":     r"'back\\slash'"
		'\'double\\"quote\'': '\'double\\"quote\'' // W source and lexeme: 'double\"quote'
		"'single\\'quote'":   "'single\\'quote'" // W source and lexeme: 'single\'quote'
		"'null\\0char'":      "'null\\0char'" // W source and lexeme: 'null\0char'
	}
	asserts.expect_token_lexeme(code_and_expected, [Kind.whitespace, .eof])!
}

fn test_hex_and_esc_escape_sequence_string_kinds() {
	// `\xHH` (hex) and `\e` (ESC) escapes
	code_and_expected := {
		r'"\x1b[0m"':   [Kind.string]
		r'"\e[31m"':    [Kind.string]
		r'"\x41BC"':    [Kind.string]
		r"'\x1b[2J'":   [Kind.string]
		r"'esc\eterm'": [Kind.string]
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .eof])!
}
