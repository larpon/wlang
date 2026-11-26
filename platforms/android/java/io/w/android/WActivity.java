// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
package io.w.android;

import android.app.NativeActivity;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.inputmethod.InputMethodManager;

// WActivity is the activity of W apps.
// NativeActivity loads the W library specified in the AndroidManifest.xml manifest meta-data
// `android.app.lib_name` the W library implements `ANativeActivity_onCreate` (see `android` module).
public class WActivity extends NativeActivity {
	private static WActivity instance;
	private boolean isFullscreen;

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

	// setFullscreen hides the status and navigation bars (immersive mode) if `fullscreen`, or shows them.
	public void setFullscreen(final boolean fullscreen) {
		runOnUiThread(new Runnable() {
			@Override
			public void run() {
				isFullscreen = fullscreen;
				applySystemBars();
			}
		});
	}

	// applySystemBars shows or hides the system bars of the window for `isFullscreen`.
	@SuppressWarnings("deprecation")
	private void applySystemBars() {
		if (Build.VERSION.SDK_INT >= 30) {
			WindowInsetsController controller = getWindow().getInsetsController();
			if (controller == null) {
				return;
			}
			if (isFullscreen) {
				controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
				controller.hide(WindowInsets.Type.systemBars());
			} else {
				controller.show(WindowInsets.Type.systemBars());
			}
			return;
		}
		int flags = 0;
		if (isFullscreen) {
			flags = View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
				| View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
				| View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN;
		}
		getWindow().getDecorView().setSystemUiVisibility(flags);
	}

	// onWindowFocusChanged applies the system bars again, older Android versions show them on focus changes.
	@Override
	public void onWindowFocusChanged(boolean hasFocus) {
		super.onWindowFocusChanged(hasFocus);
		if (hasFocus && isFullscreen) {
			applySystemBars();
		}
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
