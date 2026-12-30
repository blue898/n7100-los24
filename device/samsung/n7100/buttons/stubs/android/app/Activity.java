package android.app;

import android.content.Context;
import android.os.Bundle;

public class Activity extends Context {
    protected void onCreate(Bundle state) {}
    public ActionBar getActionBar() { return null; }
    public boolean onNavigateUp() { return false; }
    public void finish() {}
}
