alias RefInt = &int
alias RefU8 = &u8
alias RefChar = &char
alias RefF64 = &f64
alias RefVoid = &void
alias RefRefInt = &&int

struct RefIntField {
	p RefInt
}

fn takes(p RefInt) {}

fn id(p RefInt) RefInt {
	return p
}

// NOTE: `$typeof` of an alias is the `TypeInfo` of the alias target
fn test_alias_ref_to_primitive_target_types() {
	assert $typeof(RefInt).name == '&int'
	assert $typeof(RefInt).kind == .pointer
	assert $typeof(RefInt).elem.name == 'int'
	assert $typeof(RefU8).name == '&u8'
	assert $typeof(RefU8).elem.name == 'u8'
	assert $typeof(RefChar).name == '&char'
	assert $typeof(RefChar).elem.name == 'char'
	assert $typeof(RefF64).name == '&f64'
	assert $typeof(RefF64).elem.name == 'f64'
	assert $typeof(RefVoid).name == '&void'
	assert $typeof(RefVoid).elem.name == 'void'
	assert $typeof(RefRefInt).name == '&&int'
	assert $typeof(RefRefInt).elem.name == '&int'
}

fn test_alias_ref_to_primitive_var_keeps_alias_identity() {
	w :RefU8: nil
	assert $typeof(w).name == '&u8'
	assert w == nil
	p :RefInt: nil
	assert $typeof(p).name == '&int'
	assert p == nil
}

fn test_alias_ref_to_primitive_as_fn_param_and_return() {
	n := 42
	takes(&n)
	r := id(&n)
	assert $typeof(r).name == '&int'
	assert *r == 42
}

fn test_alias_ref_to_primitive_as_struct_field() {
	n := 7
	s :: RefIntField{p: &n}
	field_count := 0
	$for f in $typeof(RefIntField).fields {
		assert f.name == 'p'
		assert f.type.name == '&int'
		field_count += 1
	}
	assert field_count == 1
	assert $typeof(s.p).name == '&int'
	assert *s.p == 7
}
