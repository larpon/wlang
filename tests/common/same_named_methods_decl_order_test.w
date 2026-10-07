fn test_same_named_methods_decl_order() {
	assert greet == 'thing'
	o := Other{}
	assert o.greet() == 'other'
}

greet := make_greet()

fn make_greet() string {
	t := Thing{}
	return t.greet()
}

struct Other {
	v int
}

fn (o &Other) greet() string {
	return 'other'
}

struct Thing {
	v int
}

fn (t &Thing) greet() string {
	return 'thing'
}
