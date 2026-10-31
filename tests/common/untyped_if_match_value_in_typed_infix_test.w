fn test_if_value_takes_type_of_other_operand() {
	is_big := true
	half := (if is_big { 1 } else { 2 }) + f64(0.5)
	assert half == 1.5
	big := (if is_big { 5000000000 } else { 2 }) + i64(1)
	assert big == 5000000001
	wrapped := (if is_big { 255 } else { 0 }) + u8(1)
	assert wrapped == 0
}

fn test_match_value_takes_type_of_other_operand() {
	count := 3
	ratio := (match count {
		3 { 3 }
		else { 2 }
	}) / f64(2)
	assert ratio == 1.5
}
