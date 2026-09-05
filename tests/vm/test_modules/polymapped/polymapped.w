pub struct Mapped.<$T> {
	res        $T
	no_matches []string
}

pub fn make_mapped(nm string) Mapped.<$T> {
	m := Mapped.<T>{res: T{}}
	m.no_matches << nm
	return m
}
