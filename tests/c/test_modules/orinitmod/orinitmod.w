fn find(name string) !string {
	if name == 'x' {
		return 'found'
	}
	return error('not found')
}

// module globals initialized via `or { }` ...
pub found := find('x') or { '' }
pub missing := find('y') or { 'default' }
