package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;

import android.content.Intent;
import com.dexterous.flutterlocalnotifications.models.NotificationDetails;
import com.google.gson.Gson;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

@RunWith(RobolectricTestRunner.class)
public class LaunchIntentFlagsTest {
  @Test
  public void addLaunchIntentFlags_leavesIntentUnchanged_whenFlagsAreNull() {
    Intent intent = new Intent().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);

    FlutterLocalNotificationsPlugin.addLaunchIntentFlags(intent, null);

    assertEquals(Intent.FLAG_ACTIVITY_NEW_TASK, intent.getFlags());
  }

  @Test
  public void addLaunchIntentFlags_addsFlagsToExistingFlags() {
    Intent intent = new Intent().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);

    FlutterLocalNotificationsPlugin.addLaunchIntentFlags(
        intent, new int[] {Intent.FLAG_ACTIVITY_CLEAR_TOP, Intent.FLAG_ACTIVITY_SINGLE_TOP});

    assertEquals(
        Intent.FLAG_ACTIVITY_NEW_TASK
            | Intent.FLAG_ACTIVITY_CLEAR_TOP
            | Intent.FLAG_ACTIVITY_SINGLE_TOP,
        intent.getFlags());
  }

  @Test
  public void launchIntentFlags_survivePersistenceOfScheduledNotifications() {
    NotificationDetails details = new NotificationDetails();
    details.launchIntentFlags =
        new int[] {Intent.FLAG_ACTIVITY_CLEAR_TOP, Intent.FLAG_ACTIVITY_SINGLE_TOP};

    Gson gson = FlutterLocalNotificationsPlugin.buildGson();
    NotificationDetails restored = gson.fromJson(gson.toJson(details), NotificationDetails.class);

    assertArrayEquals(details.launchIntentFlags, restored.launchIntentFlags);
  }
}
