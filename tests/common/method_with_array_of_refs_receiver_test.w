struct Puppy {
	name string
}

fn (puppies []&Puppy) change_name(idx int, name string) {
	puppies[idx].name = name
}

fn test_method_with_array_of_refs_receiver() {
	a :: &Puppy{name: 'Buddy'}
	b :: &Puppy{name: 'Spot'}
	puppies := []&Puppy{}
	puppies << a
	puppies << b
	puppies.change_name(1, 'Rex')

	assert a.name == 'Buddy'
	assert b.name == 'Rex'

	assert puppies[1].name == 'Rex'
}
