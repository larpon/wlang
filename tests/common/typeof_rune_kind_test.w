alias Letter = rune

fn kind_of_value(value $T) TypeInfoKind {
	return $typeof(T).kind
}

fn kind_of_ref(value &$T) TypeInfoKind {
	return $typeof(T).kind
}

fn test_typeof_rune_kind() {
	r := rune(97)
	assert kind_of_value(r) == .rune
	assert kind_of_ref(&r) == .rune
	assert kind_of_value(`a`) == .rune
	assert $typeof(rune).kind == .rune
	assert $typeof(Letter).kind == .rune
	assert $typeof(u32).kind == .primitive
}

fn zero_value.<$T>() !$T {
	value := T{}
	return value
}

fn test_zero_value_of_rune_type_param() {
	assert zero_value.<rune>() or { `x` } == rune(0)
	assert zero_value.<Letter>() or { `x` } == rune(0)
}
