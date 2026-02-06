module asserts

import w.types

pub struct TypeCheck {
	scope_id          string
	ident             string
	type_object       types.Object
	expected_scope_id string
}

pub fn make_var_type_check(scope_id string, ident string, expected_scope_id string, expected types.Type) TypeCheck {
	return TypeCheck{
		scope_id:          scope_id
		ident:             ident
		type_object:       types.Var{
			ident: ident
			type:  expected
		}
		expected_scope_id: expected_scope_id
	}
}

pub fn make_type_check(scope_id string, ident string, expected_scope_id string, expected types.Type) TypeCheck {
	return TypeCheck{
		scope_id:          scope_id
		ident:             ident
		type_object:       expected
		expected_scope_id: expected_scope_id
	}
}
