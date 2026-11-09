$import os
$import encoding.toml

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'
c_toml_multiline_text_1 :: 'multi1 = """one"""
multi2 = """one
two"""
multi3 = """
one
two
three"""
multi4 = """
one
two
three
four
"""'
c_toml_multiline_text_2 :: "multi1 = '''one'''
multi2 = '''one
two'''
multi3 = '''
one
two
three'''
multi4 = '''
one
two
three
four
'''"
c_toml_unicode_escapes :: 'short = "\\u03B4"
long = "\\U000003B4"'

fn test_multiline_strings() {
	for text in [c_toml_multiline_text_1, c_toml_multiline_text_2] {
		toml_doc := toml.parse_text(text) or { panic(err.msg()) }
		assert toml_doc.value('multi1').string() == 'one'
		assert toml_doc.value('multi2').string() == 'one\ntwo'
		assert toml_doc.value('multi3').string() == 'one\ntwo\nthree'
		assert toml_doc.value('multi4').string() == 'one\ntwo\nthree\nfour\n'
	}
	toml_doc := toml.parse_file(os.join_path(c_testdata_dir, 'strings_test.toml')) or { panic(err.msg()) }
	assert toml_doc.value('lit_one').string() == "'one quote'"
	assert toml_doc.value('lit_two').string() == "''two quotes''"
	assert toml_doc.value('mismatch1').string() == "aaa'''bbb"
	assert toml_doc.value('mismatch2').string() == 'aaa"""bbb'
}

fn test_unicode_escapes() {
	toml_doc := toml.parse_text(c_toml_unicode_escapes) or { panic(err.msg()) }
	assert toml_doc.value('short').string() == 'δ'
	assert toml_doc.value('long').string() == 'δ'
}

fn test_literal_strings() {
	toml_doc := toml.parse_file(os.join_path(c_testdata_dir, 'strings_test.toml')) or { panic(err.msg()) }
	assert toml_doc.value('lit1').string() == r'\'
	assert toml_doc.value('lit2').string() == r'\\'
	assert toml_doc.value('lit3').string() == r'\tricky\'
	assert toml_doc.value('ml_lit1').string() == '\\'
	assert toml_doc.value('ml_lit2').string() == '\\\n\\'
	assert toml_doc.value('ml_lit3').string() == '\\\ntricky\\\n'
}
