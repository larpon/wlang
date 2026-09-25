pub struct Table {
	name string
	pos  #[string]int
}

pub fn make() Table {
	t := Table{
		name: 'a'
		pos:  #[string]int{}
	}
	t.pos['x'] = 1
	return t
}
