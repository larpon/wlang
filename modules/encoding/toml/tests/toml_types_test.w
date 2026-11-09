$import strconv
$import encoding.toml

fn test_string() {
	toml_doc := toml.parse_text('string = "test string"') or { panic(err.msg()) }
	value := toml_doc.value('string')
	assert value == toml.to_any('test string')
	assert value.string() == 'test string'
}

fn test_i64() {
	toml_doc := toml.parse_text('i64 = 120') or { panic(err.msg()) }
	value := toml_doc.value('i64')
	assert value == toml.to_any(i64(120))
	assert value.i64() == i64(120)
}

fn test_bool() {
	toml_doc := toml.parse_text('
bool_true = true
bool_false = false') or { panic(err.msg()) }
	value_true := toml_doc.value('bool_true')
	assert value_true == toml.to_any(true)
	assert value_true != toml.to_any(false)
	assert value_true.bool() == true
	value_false := toml_doc.value('bool_false')
	assert value_false == toml.to_any(false)
	assert value_false != toml.to_any(true)
	assert value_false.bool() == false
}

fn test_bool_key_is_not_value() {
	toml_doc := toml.parse_text('true = true
false = false') or { panic(err.msg()) }
	assert toml_doc.value('true') == toml.to_any(true)
	assert toml_doc.value('false') == toml.to_any(false)
}

fn test_single_letter_key() {
	toml_doc := toml.parse_text('[v]
open_sourced = "Jun 22 2019 20:20:28"') or { panic(err.msg()) }
	assert toml_doc.value('v.open_sourced').string() == 'Jun 22 2019 20:20:28'
}

fn test_hex_values() {
	// `0xb` includes the `b` character that also denotes binary via the `0b` prefix
	toml_doc := toml.parse_text('hex = 0xb') or { panic(err.msg()) }
	value := toml_doc.value('hex')
	assert value == toml.to_any(i64(11))
	assert value.i64() == 11
}

fn test_comment_as_last_value() {
	toml_doc := toml.parse_text('
test = 42
# this line has comment as last thing') or { panic(err.msg()) }
	value := toml_doc.value('test')
	assert value == toml.to_any(i64(42))
	assert value.i64() == 42
}

fn test_nan_and_inf_values() {
	for text in ['nan = nan', 'nan = nan#comment', 'nan = -nan', 'nan = +nan'] {
		toml_doc := toml.parse_text(text) or { panic(err.msg()) }
		assert toml_doc.value('nan').string() == 'nan'
	}
	for text in ['inf = inf', 'inf = +inf'] {
		toml_doc := toml.parse_text(text) or { panic(err.msg()) }
		assert toml_doc.value('inf').u64() == strconv.double_plus_infinity
	}
	toml_doc := toml.parse_text('inf = -inf') or { panic(err.msg()) }
	assert toml_doc.value('inf').u64() == strconv.double_minus_infinity
}
