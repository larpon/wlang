$import './test_modules/testrelmod' as relmod

fn classify(m relmod.Mode) int {
	return match m {
		.one {
			10
		}
		.two {
			20
		}
		.three {
			30
		}
	}
}

fn test_match_expr_enum_relmod() {
	assert classify(relmod.Mode.one) == 10
	assert classify(.two) == 20
	assert classify(.three) == 30
}
