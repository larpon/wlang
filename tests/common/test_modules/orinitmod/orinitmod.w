fn find(name string) !string {
	if name == 'x' {
		return 'found'
	}
	return error('not found')
}

// module globals initialized via `or { }` ...
pub found := find('x') or { '' }
pub missing := find('y') or { 'default' }

fn find_opt(name string) ?int {
	if name == 'x' {
		return 1
	}
	return none
}

pub missing_opt := find_opt('y') or { 5 }
pub missing_local := find_opt('y') or {
	n := 2
	n * 3
}
