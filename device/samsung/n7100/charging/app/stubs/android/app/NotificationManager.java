package android.app;

public class NotificationManager {
    public static final int IMPORTANCE_DEFAULT = 3;
    public void cancel(int id) { throw new RuntimeException(); }
    public void notify(int id, Notification notification) { throw new RuntimeException(); }
    public void createNotificationChannel(NotificationChannel channel) { throw new RuntimeException(); }
    public android.service.notification.StatusBarNotification[] getActiveNotifications() {
        throw new RuntimeException();
    }
}
