package n7100.buttons;

import android.app.ActionBar;
import android.app.Activity;
import android.content.Context;
import android.os.Bundle;
import android.preference.Preference;
import android.preference.PreferenceActivity;
import android.preference.TwoStatePreference;
import android.provider.Settings;
import android.util.Log;

/** Settings -> System -> Buttons -> Additional buttons: the switch for KeyHandler, off by default. */
public class ButtonsActivity extends PreferenceActivity
        implements Preference.OnPreferenceChangeListener {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        ActionBar bar = ((Activity) this).getActionBar();
        if (bar != null) {
            bar.setDisplayHomeAsUpEnabled(true);
        }
        ((PreferenceActivity) this).addPreferencesFromResource(R.xml.buttons);
        TwoStatePreference leftKey =
                (TwoStatePreference) ((PreferenceActivity) this).findPreference(KeyHandler.SETTING);
        leftKey.setChecked(Settings.Global.getInt(((Context) this).getContentResolver(),
                KeyHandler.SETTING, 0) == 1);
        ((Preference) leftKey).setOnPreferenceChangeListener(this);
    }

    /** False leaves the switch as it is. */
    @Override
    public boolean onPreferenceChange(Preference preference, Object value) {
        try {
            return Settings.Global.putInt(((Context) this).getContentResolver(), KeyHandler.SETTING,
                    Boolean.TRUE.equals(value) ? 1 : 0);
        } catch (SecurityException e) {
            Log.w(KeyHandler.TAG, "The setting can't be changed", e);
            return false;
        }
    }

    @Override
    public boolean onNavigateUp() {
        ((Activity) this).finish();
        return true;
    }
}
