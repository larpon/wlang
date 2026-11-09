$import encoding.toml

fn test_dates() {
	toml_txt := '
	# Offset Date-Time
	odt1 = 1979-05-27T07:32:00Z
	odt2 = 1979-05-27T00:32:00-07:00
	odt3 = 1979-05-27T00:32:00.999999-07:00
	odt4 = 1979-05-27 07:32:00Z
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
	assert toml_doc.value('odt1').string() == '1979-05-27T07:32:00Z'
	assert toml_doc.value('odt1').datetime() == toml.DateTime{datetime: '1979-05-27T07:32:00Z'}
	assert toml_doc.value('odt2').datetime() == toml.DateTime{datetime: '1979-05-27T00:32:00-07:00'}
	assert toml_doc.value('odt3').datetime() == toml.DateTime{datetime: '1979-05-27T00:32:00.999999-07:00'}
	assert toml_doc.value('odt4').datetime() == toml.DateTime{datetime: '1979-05-27 07:32:00Z'}
	assert toml_doc.value('ldt1').datetime() == toml.DateTime{datetime: '1979-05-27T07:32:00'}
	assert toml_doc.value('ldt2').datetime() == toml.DateTime{datetime: '1979-05-27T00:32:00.999999'}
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
