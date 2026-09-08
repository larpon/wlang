@[table: users]
struct LoadedUser {
	id   int @[primary]
	name string @[long: 'user-name'; xdoc: 'the name']
	age  int
}
