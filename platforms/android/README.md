# Android base files

These are the default files used by W Android apps.
The app builder (`w.build`) use them as a "base" for all other operations.
Project overrides (projects with their own `platforms/android/` folder) can end up replacing some or all of these files.
Including `AndroidManifest.xml`.

```
java/io/w/android/WActivity.java   `NativeActivity` W derrive with helpers for W's `android` module
res/mipmap/icon.png                default app icon
res/values/w_strings.xml           `w_app_name`, `w_lib_name` and `w_package_name` used by by app build
```

**NOTE** `WActivity` does NOT load the W library. `NativeActivity` loads the library specified in the manifest
meta-data `android.app.lib_name`, then call the `ANativeActivity_onCreate`, this is implemented in the W `android` module.
The library should be/is built with `wlang -shared -os android -arch <arch>`.

Methods of `WActivity` used by the `android` module:

| Method | JNI signature | Used by |
|---|---|---|
| `static WActivity getWActivity()` | `()Lio/w/android/WActivity;` | Java code |
| `void uiRun(long call, long data)` | `(JJ)V` | `android.ui.run` |
| `native void onUIRun(long call, long data)` | `(JJ)V` | registered by `android.ui.run` |
| `void showSoftKeyboard()` | `()V` | `android.show_keyboard`, `gfx` `set_soft_keyboard` |
| `void hideSoftKeyboard()` | `()V` | `android.hide_keyboard`, `gfx` `set_soft_keyboard` |
