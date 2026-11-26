$import w.build.android

fn test_check_package_id() {
	android.check_package_id('org.example.game')!
	android.check_package_id('io.w.android')!
	for id, msg in #{
		'org..x': 'empty segments'
		'org': 'too few segments'
		'1org.x': 'can not start with a digit'
		'Org.x': 'should start with a small letter'
		'org.class.x': 'is a keyword'
		'org.x.123': 'can not be all digits'
		'org.my-app': 'is not allowed'
	} {
		android.check_package_id(id) or {
			assert err.msg().contains(msg), '${id}: ${err.msg()}'
			continue
		}
		assert false, id
	}
}

fn test_check_no_developer_team_package_id() {
	android.check_no_developer_team_package_id('org.example.game', 'io.w.android')!
	android.check_no_developer_team_package_id('io.w.android.game', 'io.w.android') or {
		assert err.msg().contains('default package id namespace')
		return
	}
	assert false
}
