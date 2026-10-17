$import './test_modules/fixedrowmod' as fixedrowmod

struct ElemRowContainer {
	row fixedrowmod.ElemRow
}

fn test_str_of_struct_holding_module_struct_with_fixed_array_of_other_module_type() {
	c := ElemRowContainer{}
	assert '${c}' == 'ElemRowContainer {\n  row: ElemRow {\n    elems: [Elem {\n      v: 0\n    }, Elem {\n      v: 0\n    }]\n  }\n}'
}
