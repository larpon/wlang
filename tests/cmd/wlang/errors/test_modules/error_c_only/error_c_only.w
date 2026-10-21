$if @backend.vm {
	$error('`error_c_only` needs the C backend, run with `-b c`')
}

pub fn name() string {
	return 'error_c_only'
}
