$import jni
$import jni.android

// The helpers need an Android device, the test only compiles them.

is_on_device := false // TODO: actually run this in an emulator test at some point

fn ui_job(data &void) {}

fn test_helpers_compile() {
	android.run_on_ui_thread(ui_job, nil) or {
		assert err.msg().contains('UI thread')
	}
	if is_on_device {
		env := &jni.Env(nil)
		activity := jni.Object{}
		android.use_app_class_loader(env, activity) or {}
		android.toast(env, activity, 'hello', .short) or {}
		android.set_keyboard_visible(env, activity, true) or {}
		android.is_keyboard_visible(env, activity) or {}
	}
}
