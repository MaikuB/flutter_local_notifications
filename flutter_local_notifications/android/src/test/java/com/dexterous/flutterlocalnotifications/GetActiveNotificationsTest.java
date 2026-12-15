package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.ResolveInfo;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.test.core.app.ApplicationProvider;
import io.flutter.embedding.engine.plugins.FlutterPlugin.FlutterPluginBinding;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.ShadowPackageManager;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 35)
public class GetActiveNotificationsTest {
  private FlutterLocalNotificationsPlugin plugin;

  @Before
  public void before() {
    Context context = ApplicationProvider.getApplicationContext();
    registerLauncherActivity(context);

    FlutterPluginBinding binding = mock(FlutterPluginBinding.class);
    when(binding.getApplicationContext()).thenReturn(context);
    when(binding.getBinaryMessenger()).thenReturn(mock(BinaryMessenger.class));
    plugin = new FlutterLocalNotificationsPlugin();
    plugin.onAttachedToEngine(binding);
  }

  @Test
  public void getActiveNotifications_returnsThePayloadOfEachNotification() {
    show(1, "notification payload");
    show(2, "");

    List<Map<String, Object>> activeNotifications = getActiveNotifications();

    assertEquals(2, activeNotifications.size());
    for (Map<String, Object> activeNotification : activeNotifications) {
      if ((Integer) activeNotification.get("id") == 1) {
        assertEquals("notification payload", activeNotification.get("payload"));
      } else {
        assertNull(activeNotification.get("payload"));
      }
    }
  }

  private void show(int id, String payload) {
    Map<String, Object> arguments = new HashMap<>();
    arguments.put("id", id);
    arguments.put("title", "notification title");
    arguments.put("body", "notification body");
    arguments.put("payload", payload);
    arguments.put("platformSpecifics", androidNotificationDetails());
    invoke(new MethodCall("show", arguments));
  }

  private static Map<String, Object> androidNotificationDetails() {
    Map<String, Object> styleInformation = new HashMap<>();
    styleInformation.put("htmlFormatTitle", false);
    styleInformation.put("htmlFormatContent", false);

    Map<String, Object> details = new HashMap<>();
    details.put("channelId", "channelId");
    details.put("channelName", "channelName");
    details.put("importance", 3);
    details.put("channelAction", 0);
    details.put("channelBypassDnd", false);
    details.put("channelShowBadge", true);
    details.put("playSound", false);
    details.put("enableVibration", false);
    details.put("enableLights", false);
    details.put("priority", 0);
    details.put("style", 0);
    details.put("styleInformation", styleInformation);
    return details;
  }

  @SuppressWarnings("unchecked")
  private List<Map<String, Object>> getActiveNotifications() {
    return (List<Map<String, Object>>) invoke(new MethodCall("getActiveNotifications", null));
  }

  private Object invoke(MethodCall call) {
    RecordingResult result = new RecordingResult();
    plugin.onMethodCall(call, result);
    if (result.errorCode != null) {
      throw new AssertionError(call.method + " failed: " + result.errorMessage);
    }
    return result.value;
  }

  private static void registerLauncherActivity(Context context) {
    Intent launcherIntent =
        new Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .setPackage(context.getPackageName());
    ResolveInfo resolveInfo = new ResolveInfo();
    resolveInfo.activityInfo = new ActivityInfo();
    resolveInfo.activityInfo.packageName = context.getPackageName();
    resolveInfo.activityInfo.name = "MainActivity";
    ShadowPackageManager packageManager = Shadow.extract(context.getPackageManager());
    packageManager.addResolveInfoForIntent(launcherIntent, resolveInfo);
  }

  private static class RecordingResult implements MethodChannel.Result {
    Object value;
    String errorCode;
    String errorMessage;

    @Override
    public void success(@Nullable Object result) {
      value = result;
    }

    @Override
    public void error(
        @NonNull String errorCode, @Nullable String errorMessage, @Nullable Object errorDetails) {
      this.errorCode = errorCode;
      this.errorMessage = errorMessage;
    }

    @Override
    public void notImplemented() {
      errorCode = "notImplemented";
    }
  }
}
