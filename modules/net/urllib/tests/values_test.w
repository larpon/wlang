$import net.urllib

fn test_add_and_get_key_val() {
	values := urllib.make_values()
	values.add('key', 'value')
	present_val := values.get('key') or { '' }
	absent_val := values.get('key1') or { '' }
	assert present_val == 'value'
	assert absent_val == ''
	assert values.len == 1
}

fn test_get_all_with_key() {
	values := urllib.make_values()
	values.add('key', 'value1')
	values.add('key', 'value2')
	assert values.get_all('key') == ['value1', 'value2']
}

fn test_set_with_key() {
	values := urllib.make_values()
	values.add('key', 'value1')
	values.add('key', 'value2')
	values.add('key1', 'value2')
	values.set('key1', 'vlang')
	assert values.get_all('key') == ['value1', 'value2']
	assert values.get_all('key1') == ['vlang']
}

fn test_set_missing_key() {
	values := urllib.make_values()
	values.set('err', 'err1')
	assert values.get_all('err') == ['err1']
}

fn test_del_removes_all() {
	values := urllib.make_values()
	values.add('k', '1')
	values.add('k', '2')
	values.add('j', '3')
	values.del('k')
	assert values.len == 1
	assert values.get_all('k').len == 0
	assert values.get('j')? == '3'
}
