fn test_match_int() {
	assert match 1 {
		1 { 10 }
		2 { 20 }
		else { 30 }
	} == 10
	assert match 2 {
		1 { 10 }
		2 { 20 }
		else { 30 }
	} == 20
	assert match 3 {
		1 { 10 }
		2 { 20 }
		else { 30 }
	} == 30
}

fn test_match_string() {
	assert match 'b' {
		'a' { 10 }
		'b' { 20 }
		else { 30 }
	} == 20
	assert match 'z' {
		'a' { 10 }
		'b' { 20 }
		else { 30 }
	} == 30
}
