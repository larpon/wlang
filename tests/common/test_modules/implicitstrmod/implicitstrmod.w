pub enum Op {
	add
	sub
}

pub fn name(o Op) string {
	op := o.str().trim_string_left('.')
	return 'op: ${op}'
}
