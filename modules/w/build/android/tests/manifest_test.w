$import mem
$import encoding.xml
$import w.build.android

fn test_manifest_xml() {
	a := mem.default_allocator()
	o := android.make_options(a)
	o.common.app_id = 'org.example.game'
	o.lib_name = 'game'
	o.min_sdk = 21
	o.api_level = 35
	o.version_code = 3
	o.permissions << 'android.permission.VIBRATE'
	o.ensure_launch_fields()
	extras := android.PackageExtras{
		gles_version: 3
		features:     ['android.hardware.touchscreen']
		activity_xml: [
			'<intent-filter><action android:name="android.hardware.usb.action.USB_DEVICE_ATTACHED"/></intent-filter>',
		]
	}
	text := android.manifest_xml(&o, &extras)!
	doc := xml.parse(text, allocator: a)!
	m := doc.root
	assert m.attribute_value('package')? == 'org.example.game'
	assert m.attribute_value('android:versionCode')? == '3'
	sdk := m.find_child('uses-sdk')?
	assert sdk.attribute_value('android:minSdkVersion')? == '21'
	assert sdk.attribute_value('android:targetSdkVersion')? == '35'
	assert text.contains('android:glEsVersion="0x00030000"')
	assert text.contains('android:name="android.hardware.touchscreen" android:required="false"')
	assert text.contains('android.permission.VIBRATE')
	application := m.find_child('application')?
	assert application.attribute_value('android:debuggable')? == 'true'
	activity := application.find_child('activity')?
	assert activity.attribute_value('android:name')? == 'io.w.android.WActivity'
	assert activity.attribute_value('android:exported')? == 'true'
	// rotations, split screen resizes and theme changes resize the window instead of recreating the activity
	config_changes := activity.attribute_value('android:configChanges')?
	for change in ['orientation', 'screenSize', 'smallestScreenSize', 'screenLayout', 'uiMode'] {
		assert change in config_changes.split('|'), change
	}
	meta := activity.find_child('meta-data')?
	assert meta.attribute_value('android:value')? == 'game'
	assert activity.find_children('intent-filter', a).len == 2
}

fn test_manifest_xml_plugin_activity_attrs() {
	a := mem.default_allocator()
	o := android.make_options(a)
	o.ensure_launch_fields()
	extras := android.PackageExtras{
		activity_class: 'io.w.android.sdl.WSDLActivity'
		activity_attrs: #[string]string{}
	}
	extras.activity_attrs['android:configChanges'] = 'orientation|uiMode'
	extras.activity_attrs['android:launchMode'] = 'singleInstance'
	text := android.manifest_xml(&o, &extras)!
	assert text.count('android:configChanges=') == 1
	assert text.count('android:launchMode=') == 1
	doc := xml.parse(text, allocator: a)!
	application := doc.root.find_child('application')?
	activity := application.find_child('activity')?
	assert activity.attribute_value('android:name')? == 'io.w.android.sdl.WSDLActivity'
	assert activity.attribute_value('android:configChanges')? == 'orientation|uiMode'
	assert activity.attribute_value('android:launchMode')? == 'singleInstance'
}

fn test_activity_class() {
	a := mem.default_allocator()
	o := android.make_options(a)
	o.common.app_id = 'org.example.game'
	extras := android.PackageExtras{}
	o.activity_name = 'WActivity'
	assert android.activity_class(&o, &extras) == 'io.w.android.WActivity'
	o.activity_name = 'GameActivity'
	assert android.activity_class(&o, &extras) == 'org.example.game.GameActivity'
	o.activity_name = 'org.libsdl.app.SDLActivity'
	assert android.activity_class(&o, &extras) == 'org.libsdl.app.SDLActivity'
}
