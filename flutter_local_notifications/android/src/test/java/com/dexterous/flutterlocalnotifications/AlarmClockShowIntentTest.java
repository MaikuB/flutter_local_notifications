package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import android.app.AlarmManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build.VERSION_CODES;
import androidx.test.core.app.ApplicationProvider;
import com.dexterous.flutterlocalnotifications.models.DateTimeComponents;
import com.dexterous.flutterlocalnotifications.models.NotificationDetails;
import com.dexterous.flutterlocalnotifications.models.ScheduleMode;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.ShadowAlarmManager;
import org.robolectric.shadows.ShadowPackageManager;
import org.robolectric.shadows.ShadowPendingIntent;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = VERSION_CODES.UPSIDE_DOWN_CAKE)
public class AlarmClockShowIntentTest {
  private Context context;
  private ComponentName launchActivity;

  @Before
  public void before() throws Exception {
    context = ApplicationProvider.getApplicationContext();
    launchActivity = new ComponentName(context, "com.example.app.MainActivity");
    ShadowPackageManager packageManager = Shadow.extract(context.getPackageManager());
    packageManager.addActivityIfNotPresent(launchActivity);
    IntentFilter launcher = new IntentFilter(Intent.ACTION_MAIN);
    launcher.addCategory(Intent.CATEGORY_LAUNCHER);
    packageManager.addIntentFilterForActivity(launchActivity, launcher);
    ShadowAlarmManager.setCanScheduleExactAlarms(true);
  }

  @Test
  public void tappingTheNextAlarm_opensTheApp_insteadOfPostingTheNotification() {
    NotificationDetails details = new NotificationDetails();
    details.id = 7;
    details.scheduleMode = ScheduleMode.alarmClock;
    details.timeZoneName = "UTC";
    details.matchDateTimeComponents = DateTimeComponents.Time;
    details.scheduledDateTime =
        DateTimeFormatter.ISO_LOCAL_DATE_TIME.format(LocalDateTime.now().withNano(0));

    // A daily notification fired and arms its next occurrence as an alarm clock.
    FlutterLocalNotificationsPlugin.scheduleNextNotification(context, details);

    AlarmManager alarmManager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
    AlarmManager.AlarmClockInfo nextAlarm = alarmManager.getNextAlarmClock();
    assertNotNull("no alarm clock was set", nextAlarm);
    ShadowPendingIntent showIntent = Shadow.extract(nextAlarm.getShowIntent());
    assertTrue("the show intent is not an activity", showIntent.isActivityIntent());
    assertEquals(launchActivity, showIntent.getSavedIntent().getComponent());
  }
}
