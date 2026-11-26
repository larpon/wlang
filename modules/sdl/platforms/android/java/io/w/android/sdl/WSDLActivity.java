package io.w.android.sdl;

import android.util.Log;
import android.os.Bundle;
import org.libsdl.app.SDLActivity;

public class WSDLActivity extends SDLActivity {
    private static final String TAG = "SDL";

    /** Called when the activity is first created. */
    @Override
    public void onCreate(Bundle savedInstanceState)
    {
        super.onCreate(savedInstanceState);
        Log.v(TAG, "onCreate()");
        // Force landscape
        //this.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE);
    }

    /**
     * This method is called by SDL before loading the native shared libraries.
     * It can be overridden to provide names of shared libraries to be loaded.
     * SDL is linked statically into "libmain.so", which also has the application entry point ("SDL_main").
     * @return names of shared libraries to be loaded.
     */
    @Override
    protected String[] getLibraries() {
        Log.v(TAG, "getLibraries()");
        return new String[] {
            "main"
        };
    }
}
