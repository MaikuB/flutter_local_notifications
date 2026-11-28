package com.dexterous.flutterlocalnotifications;

import android.content.BroadcastReceiver;

import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;

final class ScheduledNotificationTaskQueue {
  // AlarmManager and the pending cache form one state. Serialize operations from all
  // Flutter engines and both receivers so a cache update cannot undo another operation.
  private static final Executor executor =
      Executors.newSingleThreadExecutor(task -> new Thread(task, "flutter-local-notifications"));

  private ScheduledNotificationTaskQueue() {}

  static void execute(Runnable task) {
    executor.execute(task);
  }

  static void executeBroadcast(BroadcastReceiver.PendingResult pendingResult, Runnable task) {
    try {
      execute(
          () -> {
            try {
              task.run();
            } finally {
              pendingResult.finish();
            }
          });
    } catch (RejectedExecutionException e) {
      pendingResult.finish();
      throw e;
    }
  }
}
