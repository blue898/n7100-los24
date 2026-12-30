package n7100.buttons;

import android.content.Context;
import android.os.Handler;
import android.os.PowerManager;
import android.provider.Settings;
import android.util.Log;
import android.view.KeyEvent;
import android.view.WindowManagerGlobal;

import com.android.internal.os.DeviceKeyHandler;
import com.android.server.LocalServices;
import com.android.server.policy.WindowManagerPolicy;

/**
 * The key left of Home (recent apps, rootdir/keylayout/tm2-touchkey.kl) on the lock screen: Android
 * ignores it there. With the switch of ButtonsActivity it does what the Menu key did on Samsung's
 * firmware, it asks for the PIN or unlocks. Everywhere else, and without the switch, nothing changes.
 *
 * Runs in the system server (config_deviceKeyHandlerLibs in overlay/LineageSdkN7100), which only
 * catches exceptions here: an error, as from a method this Android doesn't have, would restart it.
 */
public class KeyHandler implements DeviceKeyHandler, Runnable {
    static final String TAG = "n7100-buttons";
    static final String SETTING = "n7100_left_key_unlocks";

    private final Context mContext;
    private final Handler mHandler;
    private long mLastPress = -1;

    public KeyHandler(Context context) {
        mContext = context;
        mHandler = new Handler(context.getMainLooper());
    }

    /** On the thread that reads all keys and touches: only looks at the event and passes it on. */
    @Override
    public KeyEvent handleKeyEvent(KeyEvent event) {
        // when the key is let go, as with the Menu key; some events come by a second time
        if (event.getKeyCode() == KeyEvent.KEYCODE_APP_SWITCH
                && event.getAction() == KeyEvent.ACTION_UP
                && !event.isCanceled() && event.getDownTime() != mLastPress) {
            mLastPress = event.getDownTime();
            mHandler.post(this);
        }
        return event;
    }

    @Override
    public void run() {
        try {
            if (Settings.Global.getInt(mContext.getContentResolver(), SETTING, 0) != 1) {
                return;
            }
            // not with a call or the camera in front of the lock screen
            WindowManagerPolicy policy = LocalServices.getService(WindowManagerPolicy.class);
            if (policy.isKeyguardShowingAndNotOccluded()
                    && mContext.getSystemService(PowerManager.class).isInteractive()) {
                WindowManagerGlobal.getWindowManagerService().dismissKeyguard(null, null);
            }
        } catch (Throwable e) {
            Log.w(TAG, "The left key can't unlock", e);
        }
    }
}
