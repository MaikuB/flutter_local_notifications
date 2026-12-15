package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertTrue;

import android.app.Activity;
import android.app.NotificationManager;
import android.content.BroadcastReceiver.PendingResult;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ActivityInfo;
import android.content.pm.ResolveInfo;
import androidx.test.core.app.ApplicationProvider;
import com.dexterous.flutterlocalnotifications.models.NotificationChannelAction;
import com.dexterous.flutterlocalnotifications.models.NotificationDetails;
import com.dexterous.flutterlocalnotifications.models.NotificationStyle;
import com.google.gson.Gson;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel.Result;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.ShadowBroadcastPendingResult;
import org.robolectric.shadows.ShadowBroadcastReceiver;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.shadows.ShadowPackageManager;
import org.robolectric.util.ReflectionHelpers;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 30)
public class ScheduledNotificationReceiverTest {
  private static final String ACTION = "test.deliverScheduledNotification";
  private static final String SCHEDULED_NOTIFICATIONS = "scheduled_notifications";

  @Test
  public void oneShotDeliveryFinishesInTheBackgroundAndPreservesOtherSchedules() throws Exception {
    Context context = ApplicationProvider.getApplicationContext();
    Intent launcher = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
    launcher.setPackage(context.getPackageName());
    ResolveInfo launchActivity = new ResolveInfo();
    launchActivity.activityInfo = new ActivityInfo();
    launchActivity.activityInfo.packageName = context.getPackageName();
    launchActivity.activityInfo.name = Activity.class.getName();
    ShadowPackageManager packageManager = Shadow.extract(context.getPackageManager());
    packageManager.addResolveInfoForIntent(launcher, launchActivity);

    NotificationDetails delivered = NotificationDetails.from(scheduleArguments(41));
    NotificationDetails stillPending = NotificationDetails.from(scheduleArguments(42));

    Gson gson = FlutterLocalNotificationsPlugin.buildGson();
    context
        .getSharedPreferences(SCHEDULED_NOTIFICATIONS, Context.MODE_PRIVATE)
        .edit()
        .putString(SCHEDULED_NOTIFICATIONS, gson.toJson(List.of(delivered, stillPending)))
        .apply();

    ScheduledNotificationReceiver receiver = new ScheduledNotificationReceiver();
    context.registerReceiver(receiver, new IntentFilter(ACTION));
    FlutterLocalNotificationsPlugin plugin = new FlutterLocalNotificationsPlugin();
    ReflectionHelpers.setField(plugin, "applicationContext", context);
    CountDownLatch releaseQueue = new CountDownLatch(1);
    ScheduledNotificationTaskQueue.execute(
        () -> {
          try {
            releaseQueue.await();
          } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
          }
        });

    try {
      context.sendBroadcast(
          new Intent(ACTION)
              .putExtra(
                  FlutterLocalNotificationsPlugin.NOTIFICATION_DETAILS, gson.toJson(delivered)));
      ShadowLooper.idleMainLooper();

      ShadowBroadcastReceiver shadowReceiver = Shadow.extract(receiver);
      assertTrue(shadowReceiver.wentAsync());
      PendingResult pendingResult = shadowReceiver.getOriginalPendingResult();
      ShadowBroadcastPendingResult shadowPendingResult = Shadow.extract(pendingResult);
      assertFalse(shadowPendingResult.getFuture().isDone());

      Reply scheduled = new Reply();
      plugin.onMethodCall(new MethodCall("zonedSchedule", scheduleArguments(43)), scheduled);
      Reply pending = new Reply();
      plugin.onMethodCall(new MethodCall("pendingNotificationRequests", null), pending);
      assertFalse(scheduled.value.isDone());
      assertFalse(pending.value.isDone());

      releaseQueue.countDown();
      shadowPendingResult.getFuture().get(5, TimeUnit.SECONDS);
      scheduled.value.get(5, TimeUnit.SECONDS);
      @SuppressWarnings("unchecked")
      List<Map<String, Object>> requests =
          (List<Map<String, Object>>) pending.value.get(5, TimeUnit.SECONDS);
      assertNotEquals(Thread.currentThread(), pending.thread);
      assertEquals(
          List.of(42, 43),
          requests.stream().map(request -> request.get("id")).collect(Collectors.toList()));

      NotificationManager manager = context.getSystemService(NotificationManager.class);
      assertEquals(41, manager.getActiveNotifications()[0].getId());
    } finally {
      releaseQueue.countDown();
      context.unregisterReceiver(receiver);
    }
  }

  private static Map<String, Object> scheduleArguments(int id) {
    Map<String, Object> platformSpecifics =
        Map.of(
            "style",
            NotificationStyle.Default.ordinal(),
            "styleInformation",
            Map.of("htmlFormatTitle", false, "htmlFormatContent", false),
            "channelId",
            "test",
            "channelName",
            "Test channel",
            "channelAction",
            NotificationChannelAction.CreateIfNotExists.ordinal(),
            "importance",
            NotificationManager.IMPORTANCE_DEFAULT,
            "priority",
            0,
            "playSound",
            false,
            "scheduleMode",
            "inexact");
    return Map.of(
        "id", id,
        "title", "Scheduled notification",
        "scheduledDateTime", "2099-01-01T12:00:00",
        "timeZoneName", "UTC",
        "platformSpecifics", platformSpecifics);
  }

  private static final class Reply implements Result {
    final CompletableFuture<Object> value = new CompletableFuture<>();
    Thread thread;

    @Override
    public void success(Object result) {
      thread = Thread.currentThread();
      value.complete(result);
    }

    @Override
    public void error(String errorCode, String errorMessage, Object errorDetails) {
      value.completeExceptionally(new AssertionError(errorCode + ": " + errorMessage));
    }

    @Override
    public void notImplemented() {
      value.completeExceptionally(new AssertionError("Unexpected unimplemented method"));
    }
  }
}
