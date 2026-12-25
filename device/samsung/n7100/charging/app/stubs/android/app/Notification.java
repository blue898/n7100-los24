package android.app;

public class Notification {
    public static final String CATEGORY_STATUS = "status";
    public static final int VISIBILITY_PUBLIC = 1;
    public long when;

    public abstract static class Style { }

    public static class BigTextStyle extends Style {
        public BigTextStyle bigText(CharSequence text) { throw new RuntimeException(); }
    }

    public static class Builder {
        public Builder(android.content.Context context, String channel) { }
        public Builder setSmallIcon(int icon) { throw new RuntimeException(); }
        public Builder setContentTitle(CharSequence title) { throw new RuntimeException(); }
        public Builder setContentText(CharSequence text) { throw new RuntimeException(); }
        public Builder setStyle(Style style) { throw new RuntimeException(); }
        public Builder setContentIntent(PendingIntent intent) { throw new RuntimeException(); }
        public Builder setCategory(String category) { throw new RuntimeException(); }
        public Builder setVisibility(int visibility) { throw new RuntimeException(); }
        public Builder setOnlyAlertOnce(boolean once) { throw new RuntimeException(); }
        public Builder setLocalOnly(boolean local) { throw new RuntimeException(); }
        public Builder setShowWhen(boolean show) { throw new RuntimeException(); }
        public Builder setWhen(long when) { throw new RuntimeException(); }
        public Notification build() { throw new RuntimeException(); }
    }
}
