$import os
$import encoding.toml

// tests a memory corruption known from V's `toml` module
c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn test_toml_known_memory_corruption() {
	toml_text := os.read_file(os.join_path(c_testdata_dir, 'toml_test.toml')) or { panic(err.msg()) }
	toml_doc := toml.parse_text(toml_text) or { panic(err.msg()) }
	owner := toml_doc.value('owner').as_map()
	any_name := owner.value('name')
	assert any_name.string() == 'Tom Preston-Werner'
	assert toml_doc.value('owner.name').string() == 'Tom Preston-Werner'
	assert any_name.string() == 'Tom Preston-Werner'
	assert toml_doc.value('owner.name').string() == 'Tom Preston-Werner'
}

fn test_toml_known_memory_corruption_2() {
	toml_txt := '
	# Local Date-Time
	ldt1 = 1979-05-27T07:32:00
	ldt2 = 1979-05-27T00:32:00.999999
	# Local Date
	ld1 = 1979-05-27
	# Local Time
	lt1 = 07:32:00
	lt2 = 00:32:00.999999
'
	toml_doc := toml.parse_text(toml_txt) or { panic(err.msg()) }
	ldt1 := toml_doc.value('ldt1')
	assert ldt1.string() == '1979-05-27T07:32:00'
	assert ldt1.datetime() == toml.DateTime{datetime: '1979-05-27T07:32:00'}
	assert ldt1.string() == '1979-05-27T07:32:00'
	ld1 := toml_doc.value('ld1')
	assert ld1.date() == toml.Date{date: '1979-05-27'}
	assert ld1.string() == '1979-05-27'
	lt1 := toml_doc.value('lt1')
	assert lt1.time() == toml.Time{time: '07:32:00'}
	assert lt1.string() == '07:32:00'
	lt2 := toml_doc.value('lt2')
	assert lt2.time() == toml.Time{time: '00:32:00.999999'}
	assert lt2.string() == '00:32:00.999999'
}
