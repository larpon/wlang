// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
package io.w.android;

import android.app.NativeActivity;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.inputmethod.InputMethodManager;

// WActivity is the activity of W apps.
// NativeActivity loads the W library specified in the AndroidManifest.xml manifest meta-data
// `android.app.lib_name` the W library implements `ANativeActivity_onCreate` (see `android` module).
public class WActivity extends NativeActivity {
	private static WActivity instance;

	// getWActivity returns the running activity, or null.
	public static WActivity getWActivity() {
		return instance;
	}

	@Override
	protected void onCreate(Bundle savedInstanceState) {
		instance = this;
		super.onCreate(savedInstanceState);
	}

	@Override
	protected void onDestroy() {
		super.onDestroy();
		if (instance == this) {
			instance = null;
		}
	}

	// onUIRun runs W call `call` with `data` of `android.ui.run`.
  // onUIRun is registered by the W library
	public native void onUIRun(long call, long data);

	// uiRun runs `onUIRun(call, data)` on the UI thread.
	public void uiRun(final long call, final long data) {
		runOnUiThread(new Runnable() {
			@Override
			public void run() {
				onUIRun(call, data);
			}
		});
	}

	// showSoftKeyboard shows the soft keyboard for the activity window.
	public void showSoftKeyboard() {
		runOnUiThread(new Runnable() {
			@Override
			public void run() {
				InputMethodManager manager = (InputMethodManager)getSystemService(Context.INPUT_METHOD_SERVICE);
				View view = getWindow().getDecorView();
				if (Build.VERSION.SDK_INT < 33) {
					manager.toggleSoftInput(InputMethodManager.SHOW_FORCED, 0);
				} else {
					view.requestFocus();
					manager.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT);
				}
			}
		});
	}

	// hideSoftKeyboard hides the soft keyboard of the activity window.
	public void hideSoftKeyboard() {
		runOnUiThread(new Runnable() {
			@Override
			public void run() {
				InputMethodManager manager = (InputMethodManager)getSystemService(Context.INPUT_METHOD_SERVICE);
				manager.hideSoftInputFromWindow(getWindow().getDecorView().getWindowToken(), 0);
			}
		});
	}
}
