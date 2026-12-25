package android.content;

public class Intent {
    public static final String ACTION_POWER_USAGE_SUMMARY = "android.intent.action.POWER_USAGE_SUMMARY";
    public Intent(String action) { }
    public String getStringExtra(String name) { throw new RuntimeException(); }
    public boolean getBooleanExtra(String name, boolean value) { throw new RuntimeException(); }
    public int getIntExtra(String name, int value) { throw new RuntimeException(); }
}
