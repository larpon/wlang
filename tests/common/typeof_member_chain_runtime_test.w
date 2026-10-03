struct User {
	id   i64 @[primary]
	name string
	age  int
	tmp  int @[skip]
}

fn test_typeof_member_chain_runtime() {
	tl :: $typeof(User).name.to_lower(context.@allocator)
	assert tl == 'user'
	assert $typeof(User).name == 'User'
	assert $typeof(User).kind == TypeInfoKind.struct
	assert $typeof(User).size > 0
	assert $typeof(int).size == 4
	assert $typeof(string).kind == TypeInfoKind.string
	println($typeof(User).name)
}
