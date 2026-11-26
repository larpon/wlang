$import jni

@[export: 'JNI_OnLoad']
fn on_load(vm &jni.JavaVM, reserved &void) i32 {
	return jni.c_version_1_6
}

@[jni_export: 'io.w.SharedTest.add']
fn add(env &jni.Env, cls &void, a i32, b i32) i32 {
	return a + b
}

@[jni_export: 'io.w.SharedTest.greet']
fn greet(env &jni.Env, cls &void, name &void) &void {
	text := env.read_string(jni.String{ref: name}) or { return nil }
	greeting := env.string('hello ${text} from W') or { return nil }
	return greeting.ref
}
