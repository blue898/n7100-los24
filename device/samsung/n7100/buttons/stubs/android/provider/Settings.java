package android.provider;

import android.content.ContentResolver;

public final class Settings {
    public static final class Global {
        public static int getInt(ContentResolver r, String name, int def) { return def; }
        public static boolean putInt(ContentResolver r, String name, int value) { return true; }
    }
}
