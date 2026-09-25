pub enum Kind {
	program
	module_type
}

pub struct Tree {
	kind Kind
}

pub fn pick(t &Tree) string {
	return if t.kind == .module { 'm' } else { 'p' }
}
