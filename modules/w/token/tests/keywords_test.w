$import w
$import w.token

fn test_keywords_are_keyword_kinds() {
	for keyword in w.c_keywords {
		assert token.lookup_ident_kind(keyword).is_keyword(), keyword
	}
}

fn test_keywords_list_all_keyword_kinds() {
	keyword_kind_count := int(token.Kind.keywords_end) - int(token.Kind.keywords_begin) - 1
	assert w.c_keywords.len == keyword_kind_count
}
