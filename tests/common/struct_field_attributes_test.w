@[table: users]
struct User {
	id   int @[primary]
	name string @[index]
	age  int
}

fn test_struct_field_attributes() {
	ti :: $typeof(User)
	assert ti.attributes.len == 1
	assert ti.attributes[0] == 'table: users'

	id_attrs := 0
	name_attrs := 0
	age_attrs := 0
	$for field in $typeof(User).fields {
		if field.name == 'id' {
			id_attrs = field.attributes.len
			assert field.attributes[0] == 'primary'
		}
		if field.name == 'name' {
			name_attrs = field.attributes.len
			assert field.attributes[0] == 'index'
		}
		if field.name == 'age' {
			age_attrs = field.attributes.len
		}
	}
	assert id_attrs == 1
	assert name_attrs == 1
	assert age_attrs == 0
}
