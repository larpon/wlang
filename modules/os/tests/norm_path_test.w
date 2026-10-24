$import os

fn test_norm_path() {
	a := context.temp_allocator
	$if @os.windows {
		assert os.norm_path(r'C:/path/to//file.v\\', a) == r'C:\path\to\file.v'
		assert os.norm_path(r'C:path\.\..\\\.\to//file.v', a) == r'C:to\file.v'
		assert os.norm_path(r'D:path\.\..\..\\\\.\to//dir/..\', a) == r'D:..\to'
		assert os.norm_path(r'D:/path\.\..\/..\file.v', a) == r'D:\file.v'
		assert os.norm_path(r'', a) == '.'
		assert os.norm_path(r'/', a) == '\\'
		assert os.norm_path(r'\/', a) == '\\'
		assert os.norm_path(r'path\../dir\..', a) == '.'
		assert os.norm_path(r'.\.\', a) == '.'
		assert os.norm_path(r'G:.\.\dir\././\.\.\\\\///to/././\file.v/./\\', a) == r'G:dir\to\file.v'
		assert os.norm_path(r'G:\..\..\.\.\file.v\\\.', a) == r'G:\file.v'
		assert os.norm_path(r'\\Server\share\\\dir/..\file.v\./.', a) == r'\\Server\share\file.v'
		assert os.norm_path(r'\\.\device\\\dir/to/./file.v\.', a) == r'\\.\device\dir\to\file.v'
		assert os.norm_path(r'C:dir/../dir2/../../../file.v', a) == r'C:..\..\file.v'
		assert os.norm_path(r'\\.\C:\\\Users/\Documents//..', a) == r'\\.\C:\Users'
		assert os.norm_path(r'\\.\C:\Users', a) == r'\\.\C:\Users'
		assert os.norm_path(r'\\', a) == '\\'
		assert os.norm_path(r'//', a) == '\\'
		assert os.norm_path(r'\\\', a) == '\\'
		assert os.norm_path(r'.', a) == '.'
		assert os.norm_path(r'\\Server', a) == '\\Server'
		assert os.norm_path(r'\\Server\', a) == '\\Server'
		return
	}
	assert os.norm_path('/path/././../to/file//file.v/.', a) == '/to/file/file.v'
	assert os.norm_path('path/././to/files/../../file.v/.', a) == 'path/file.v'
	assert os.norm_path('path/././/../../to/file.v/.', a) == '../to/file.v'
	assert os.norm_path('/path/././/../..///.././file.v/././', a) == '/file.v'
	assert os.norm_path('path/././//../../../to/dir//.././file.v/././', a) == '../../to/file.v'
	assert os.norm_path('path/../dir/..', a) == '.'
	assert os.norm_path('../dir/..', a) == '..'
	assert os.norm_path('/../dir/..', a) == '/'
	assert os.norm_path('//././dir/../files/././/file.v', a) == '/files/file.v'
	assert os.norm_path('/\\../dir/////////.', a) == '/\\../dir'
	assert os.norm_path('/home/', a) == '/home'
	assert os.norm_path('/home/////./.', a) == '/home'
	assert os.norm_path('...', a) == '...'
}
