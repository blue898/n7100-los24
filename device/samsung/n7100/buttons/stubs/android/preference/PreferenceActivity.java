package android.preference;

import android.app.Activity;

public abstract class PreferenceActivity extends Activity {
    public void addPreferencesFromResource(int id) {}
    public Preference findPreference(CharSequence key) { return null; }
}
