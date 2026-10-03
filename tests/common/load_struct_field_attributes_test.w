$load './loaded_struct_with_field_attributes.w'

fn test_load_struct_field_attributes() {
	ti := $typeof(LoadedUser)
	assert ti.attributes.len == 1
	assert ti.attributes[0] == 'table: users'

	id_attrs := 0
	name_attrs := 0
	age_attrs := 0
	$for field in $typeof(LoadedUser).fields {
		if field.name == 'id' {
			id_attrs = field.attributes.len
			assert field.attributes[0] == 'primary'
		}
		if field.name == 'name' {
			name_attrs = field.attributes.len
			assert field.attributes[0] == 'long: user-name'
			assert field.attributes[1] == 'xdoc: the name'
		}
		if field.name == 'age' {
			age_attrs = field.attributes.len
		}
	}
	assert id_attrs == 1
	assert name_attrs == 2
	assert age_attrs == 0
}
