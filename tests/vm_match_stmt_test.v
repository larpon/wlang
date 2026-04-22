import w.asserts
import w.bytecode { Value }

fn test_last_popped_values_of_match_stmts() {
	code_and_result := {
		'match 1 { 1 { 10 } 2 { 20 } else { 30 } }':       Value(10)
		'match 2 { 1 { 10 } 2 { 20 } else { 30 } }':       Value(20)
		'match 3 { 1 { 10 } 2 { 20 } else { 30 } }':       Value(30)
		"match 'b' { 'a' { 10 } 'b' { 20 } else { 30 } }": Value(20)
		"match 'z' { 'a' { 10 } 'b' { 20 } else { 30 } }": Value(30)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
