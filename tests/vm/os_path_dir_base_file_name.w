$import os

fn test_dir() {
	assert os.dir('') == '.'
	assert os.dir('\\') == '\\'
	assert os.dir('C:\\a\\b\\c') == 'C:\\a\\b'
	assert os.dir('C:\\a\\b\\') == 'C:\\a\\b'
	assert os.dir('C:/a/b/c') == 'C:/a/b'
	assert os.dir('C:/a/b/') == 'C:/a/b'
	assert os.dir('/') == '/'
	assert os.dir('/abc') == '/'
	assert os.dir('/var/tmp/foo') == '/var/tmp'
	assert os.dir('/var/tmp/') == '/var/tmp'
	assert os.dir('os') == '.'
}

fn test_base() {
	assert os.base('') == '.'
	assert os.base('v\\vlib\\os') == 'os'
	assert os.base('v\\vlib\\os\\') == 'os'
	assert os.base('v/vlib/os') == 'os'
	assert os.base('v/vlib/os/') == 'os'
	assert os.base('filename') == 'filename'
}

fn test_file_name() {
	assert os.file_name('') == ''
	assert os.file_name('v\\vlib\\os\\os.v') == 'os.v'
	assert os.file_name('v\\vlib\\os\\') == ''
	assert os.file_name('v\\vlib\\os') == 'os'
	assert os.file_name('v/vlib/os/os.v') == 'os.v'
	assert os.file_name('v/vlib/os/') == ''
	assert os.file_name('v/vlib/os') == 'os'
	assert os.file_name('filename') == 'filename'
}

// TODO: turn into a W _test.w
fn main() {
	test_dir()
	test_base()
	test_file_name()
}
