package n7100.charging;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.icu.text.MeasureFormat;
import android.icu.util.Measure;
import android.icu.util.MeasureUnit;
import android.service.notification.StatusBarNotification;

import java.text.Format;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/**
 * Extras: reason (cold, hot or none), temp (0.1 degrees C, may be missing), update (only change the
 * notification that's there: who swiped it away doesn't get it back for each degree).
 */
public class ChargingReceiver extends BroadcastReceiver {
    private static final String CHANNEL = "charging";
    private static final int ID = 1;
    private static final int NO_TEMP = Integer.MIN_VALUE;
    /** As in androidx.core.text.util.LocalePreferences */
    private static final List<String> FAHRENHEIT = Arrays.asList("BS", "BZ", "KY", "PR", "PW", "US");

    @Override
    public void onReceive(Context context, Intent intent) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        String reason = intent.getStringExtra("reason");
        int text;

        // tells the sender that this has been running
        setResultCode(1);

        if ("cold".equals(reason)) {
            text = R.string.cold;
        } else if ("hot".equals(reason)) {
            text = R.string.hot;
        } else {
            manager.cancel(ID);
            return;
        }

        long when = System.currentTimeMillis();
        if (intent.getBooleanExtra("update", false)) {
            StatusBarNotification[] shown = manager.getActiveNotifications();
            if (shown.length == 0) {
                return;
            }
            when = shown[0].getNotification().when;
        }

        // Once more each time: the name follows the language. Shown like any other, but silent.
        NotificationChannel channel = new NotificationChannel(CHANNEL,
                context.getString(R.string.app_name), NotificationManager.IMPORTANCE_DEFAULT);
        channel.setSound(null, null);
        channel.enableVibration(false);
        manager.createNotificationChannel(channel);

        String title = context.getString(R.string.paused);
        int temp = intent.getIntExtra("temp", NO_TEMP);
        if (temp != NO_TEMP) {
            title += " (" + degrees(temp) + ")";
        }
        manager.notify(ID, new Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_battery)
                .setContentTitle(title)
                .setContentText(context.getString(text))
                .setStyle(new Notification.BigTextStyle().bigText(context.getString(text)))
                .setContentIntent(PendingIntent.getActivity(context, 0,
                        new Intent(Intent.ACTION_POWER_USAGE_SUMMARY), PendingIntent.FLAG_IMMUTABLE))
                .setCategory(Notification.CATEGORY_STATUS)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOnlyAlertOnce(true)
                .setLocalOnly(true)
                .setShowWhen(true)
                .setWhen(when)
                .build());
    }

    private static String degrees(int tenths) {
        Locale locale = Locale.getDefault(Locale.Category.FORMAT);
        // Settings -> System -> Languages -> Regional preferences -> Temperature
        String unit = locale.getUnicodeLocaleType("mu");
        boolean fahrenheit = unit != null ? unit.startsWith("fahrenhe")
                : FAHRENHEIT.contains(locale.getCountry());
        int value = Math.round(fahrenheit ? tenths * 0.18f + 32 : tenths / 10f);

        Format format = MeasureFormat.getInstance(locale, MeasureFormat.FormatWidth.SHORT);

        return format.format(new Measure(value,
                fahrenheit ? MeasureUnit.FAHRENHEIT : MeasureUnit.CELSIUS));
    }
}
