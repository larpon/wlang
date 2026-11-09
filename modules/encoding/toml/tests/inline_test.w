$import encoding.toml

struct Address {
	street string
	city   string
}

fn test_inline() {
	a := Address{
		street: 'Elm Street'
		city:   'Springwood'
	}
	mp := #[string]toml.Any{}
	mp['street'] = toml.to_any(a.street)
	mp['city'] = toml.to_any(a.city)
	assert mp.to_inline_toml() == '{ street = "Elm Street", city = "Springwood" }'
}
