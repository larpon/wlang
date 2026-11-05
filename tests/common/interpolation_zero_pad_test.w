fn test_interpolation_zero_pad_number() {
	n :: 42
	m :: -42
	assert '${n:05}'@temp == '00042'
	assert '${m:05}'@temp == '-0042'
	assert '${m:05d}'@temp == '-0042'
	assert '${n:-05}'@temp == '42000'
	assert '${n:08x}'@temp == '0000002a'
	assert '${u64(255).hex():016}'@temp == '00000000000000ff'
}

fn test_interpolation_zero_pad_float() {
	f :: 1.5
	g :: -1.5
	assert '${f:08.3f}'@temp == '0001.500'
	assert '${g:08.3f}'@temp == '-001.500'
	assert '${g:010.2e}'@temp == '-01.50e+00'
	assert '${g:08}'@temp == '-00001.5'
}

fn test_interpolation_zero_pad_string() {
	s :: 'ab'
	t :: '-ab'
	assert '${s:05}'@temp == '000ab'
	assert '${s:-05}'@temp == 'ab000'
	assert '${t:06}'@temp == '000-ab'
	assert '${true:06}'@temp == '00true'
}

fn test_interpolation_space_pad() {
	assert '${42:5}'@temp == '   42'
	assert '${-42:5d}'@temp == '  -42'
	assert '${-1.5:-9.2f}'@temp == '-1.50    '
	assert '${'ab':-5}'@temp == 'ab   '
}
