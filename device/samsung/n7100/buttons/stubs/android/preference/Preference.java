package android.preference;

public class Preference {
    public interface OnPreferenceChangeListener {
        boolean onPreferenceChange(Preference preference, Object value);
    }
    public void setOnPreferenceChangeListener(OnPreferenceChangeListener listener) {}
}
