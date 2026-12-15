package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import android.app.AlarmManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build.VERSION_CODES;
import androidx.test.core.app.ApplicationProvider;
import com.dexterous.flutterlocalnotifications.models.DateTimeComponents;
import com.dexterous.flutterlocalnotifications.models.NotificationDetails;
import com.dexterous.flutterlocalnotifications.models.ScheduleMode;
import com.google.gson.reflect.TypeToken;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.ShadowAlarmManager;
import org.robolectric.shadows.ShadowAlarmManager.ScheduledAlarm;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = VERSION_CODES.UPSIDE_DOWN_CAKE)
public class RescheduleWithoutExactAlarmAccessTest {
  private static final String SCHEDULED_NOTIFICATIONS = "scheduled_notifications";

  private Context context;

  @Before
  public void before() {
    context = ApplicationProvider.getApplicationContext();
    ShadowAlarmManager.setCanScheduleExactAlarms(false);
  }

  @Test
  public void afterARebootOrAnUpdate_anAlarmClockNotificationIsArmedInexactly_andKept() {
    cache(dailyNotification(7, ScheduleMode.alarmClock));

    FlutterLocalNotificationsPlugin.rescheduleNotifications(context);

    assertArmedInexactly();
    assertEquals(Collections.singletonList(7), cachedIds());
  }

  @Test
  public void afterARebootOrAnUpdate_anExactNotificationIsArmedInexactly_andKept() {
    cache(dailyNotification(7, ScheduleMode.exactAllowWhileIdle));

    FlutterLocalNotificationsPlugin.rescheduleNotifications(context);

    assertArmedInexactly();
    assertEquals(Collections.singletonList(7), cachedIds());
  }

  @Test
  public void theNextOccurrenceOfADailyNotification_isArmedInexactly_andKept() {
    NotificationDetails details = dailyNotification(8, ScheduleMode.alarmClock);
    cache(details);

    FlutterLocalNotificationsPlugin.scheduleNextNotification(context, details);

    assertArmedInexactly();
    assertEquals(Collections.singletonList(8), cachedIds());
  }

  private static NotificationDetails dailyNotification(int id, ScheduleMode scheduleMode) {
    NotificationDetails details = new NotificationDetails();
    details.id = id;
    details.scheduleMode = scheduleMode;
    details.timeZoneName = "UTC";
    details.matchDateTimeComponents = DateTimeComponents.Time;
    details.scheduledDateTime =
        DateTimeFormatter.ISO_LOCAL_DATE_TIME.format(LocalDateTime.now().plusHours(1).withNano(0));
    return details;
  }

  private void assertArmedInexactly() {
    AlarmManager alarmManager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
    ShadowAlarmManager shadowAlarmManager = Shadow.extract(alarmManager);
    ScheduledAlarm alarm = shadowAlarmManager.peekNextScheduledAlarm();
    assertNotNull("no alarm was armed", alarm);
    assertNull("armed as an alarm clock", alarm.getAlarmClockInfo());
    assertTrue("not allowed while idle", alarm.isAllowWhileIdle());
  }

  private SharedPreferences preferences() {
    return context.getSharedPreferences(SCHEDULED_NOTIFICATIONS, Context.MODE_PRIVATE);
  }

  private void cache(NotificationDetails details) {
    ArrayList<NotificationDetails> notifications = new ArrayList<>();
    notifications.add(details);
    preferences()
        .edit()
        .putString(
            SCHEDULED_NOTIFICATIONS, FlutterLocalNotificationsPlugin.buildGson().toJson(notifications))
        .commit();
  }

  private List<Integer> cachedIds() {
    String json = preferences().getString(SCHEDULED_NOTIFICATIONS, "[]");
    List<NotificationDetails> notifications =
        FlutterLocalNotificationsPlugin.buildGson()
            .fromJson(json, new TypeToken<ArrayList<NotificationDetails>>() {}.getType());
    List<Integer> ids = new ArrayList<>();
    for (NotificationDetails details : notifications) {
      ids.add(details.id);
    }
    return ids;
  }
}
