$import net.http.mime

fn test_type_of() {
	assert mime.type_of('json') == 'application/json'
	assert mime.type_of('png') == 'image/png'
	assert mime.type_of('v') == 'text/x-vlang'
	assert mime.type_of('nope') == ''
	// `rtf` belongs to `application/rtf` and `text/rtf` is last in sorting and should be choosen
	assert mime.type_of('rtf') == 'text/rtf'
}

fn test_content_type_of() {
	assert mime.content_type_of('text/html') == 'text/html; charset=utf-8'
	assert mime.content_type_of('application/json') == 'application/json; charset=utf-8'
	assert mime.content_type_of('image/png') == 'image/png'
	assert mime.content_type_of('image/nope') == ''
}

fn test_exists_and_default_ext() {
	assert mime.exists('image/png')
	assert !mime.exists('image/nope')
	assert mime.default_ext('image/jpeg') == 'jpeg'
	assert mime.default_ext('application/1d-interleaved-parityfec') == ''
	assert mime.default_ext('image/nope') == ''
}

fn test_find_type() {
	html :: mime.find_type('text/html') or { panic('text/html is known') }
	assert html.source == 'iana' && html.compressible && html.charset == ''
	assert html.extensions.starts_with('html')
	json :: mime.find_type('application/json') or { panic('application/json is known') }
	assert json.charset == 'UTF-8'
	unknown :: mime.find_type('image/nope') or { mime.Type{source: 'none'} }
	assert unknown.source == 'none'
}
