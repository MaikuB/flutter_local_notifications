#include <windows.h>  // <-- This must be the first Windows header
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <memory>

#include <optional>
#include <thread>
#include <vector>

#include "ffi_api.h"
#include "plugin.hpp"
#include "utils.hpp"

using winrt::Windows::Data::Xml::Dom::XmlDocument;

bool hasPackageIdentity() {
  if (!IsWindows8OrGreater()) return false;
  uint32_t length = 0;
  int error = GetCurrentPackageFullName(&length, nullptr);
  return error != APPMODEL_ERROR_NO_PACKAGE;
}

bool wasLaunchedByNotification() {
  return wcsstr(GetCommandLineW(), kNotificationActivatedArgument) != nullptr;
}

static ToastNotifier createToastNotifier(const NativePlugin* plugin) {
  return plugin->hasIdentity ? ToastNotificationManager::CreateToastNotifier()
                             : ToastNotificationManager::CreateToastNotifier(plugin->aumid);
}

NativePlugin* createPlugin() { return new NativePlugin(); }

// Teardown waits for the worker, which may be stuck in a COM call, so it never runs
// on the caller's thread. The reaper thread owns [plugin] from here on.
void disposePlugin(NativePlugin* plugin) {
  std::thread([plugin] { delete plugin; }).detach();
}

bool init(
  NativePlugin* plugin, char* appName, char* aumId, char* guid, char* iconPath, char* groupName,
  NativeNotificationCallback callback, NativeInitCallback onReady
) {
  // The caller's strings live in a Dart arena that is freed when this returns, so
  // everything the worker needs is copied before queueing.
  const string name(appName);
  const string aumid(aumId);
  const string clsid(guid);
  string icon;
  if (iconPath != nullptr) icon = string(iconPath);
  const string group(groupName != nullptr ? groupName : "");
  return plugin->worker.post([plugin, name, aumid, clsid, icon, group, callback, onReady] {
    try {
      if (plugin->registerApp(aumid, name, clsid, icon, callback)) {
        plugin->hasIdentity = hasPackageIdentity();
        plugin->aumid = winrt::to_hstring(aumid);
        if (!plugin->hasIdentity) plugin->group = winrt::to_hstring(group);
        plugin->isReady = true;
      }
    } catch (...) {
      // Reported as a failure below, so the caller never waits forever.
    }
    onReady(plugin->isReady);
  });
}

bool isValidXml(char* xml) {
  XmlDocument doc = XmlDocument();
  try {
    doc.LoadXml(winrt::to_hstring(xml));
    return true;
  } catch (winrt::hresult_error error) {
    return false;
  }
}

// Collects matches first: removing while iterating the scheduled view is unsafe.
// A null [tag] removes every scheduled toast.
static void removeScheduled(NativePlugin* plugin, const winrt::hstring* tag) {
  const auto notifier = createToastNotifier(plugin);
  std::vector<ScheduledToastNotification> matches;
  for (const auto notification : notifier.GetScheduledToastNotifications()) {
    if (tag == nullptr || notification.Tag() == *tag) {
      matches.push_back(notification);
    }
  }
  for (const auto& notification : matches) notifier.RemoveFromSchedule(notification);
}

bool showNotification(NativePlugin* plugin, int id, char* xml, NativeStringMap bindings) {
  // Parsing is local, so a malformed document is still reported to the caller.
  if (!isValidXml(xml)) return false;
  const string xmlCopy(xml);
  const auto bindingsCopy = copyMap(bindings);
  plugin->worker.post([plugin, id, xmlCopy, bindingsCopy] {
    if (!plugin->isReady) return;
    XmlDocument doc;
    try {
      doc.LoadXml(winrt::to_hstring(xmlCopy));
    } catch (winrt::hresult_error error) {
      return;
    }
    ToastNotification notification(doc);
    notification.Tag(winrt::to_hstring(id));
    if (!plugin->group.empty()) notification.Group(plugin->group);
    notification.Data(dataFromPairs(bindingsCopy));
    createToastNotifier(plugin).Show(notification);
  });
  return true;
}

bool scheduleNotification(NativePlugin* plugin, int id, char* xml, int64_t time) {
  if (!isValidXml(xml)) return false;
  const string xmlCopy(xml);
  plugin->worker.post([plugin, id, xmlCopy, time] {
    if (!plugin->isReady) return;
    XmlDocument doc;
    try {
      doc.LoadXml(winrt::to_hstring(xmlCopy));
    } catch (winrt::hresult_error error) {
      return;
    }
    const auto tag = winrt::to_hstring(id);
    removeScheduled(plugin, &tag);
    const auto deliveryTime = winrt::clock::from_time_t(time);
    // The job may run late behind a stalled call, and AddToSchedule throws for a past time.
    if (deliveryTime <= winrt::clock::now()) {
      ToastNotification notification(doc);
      notification.Tag(tag);
      if (!plugin->group.empty()) notification.Group(plugin->group);
      createToastNotifier(plugin).Show(notification);
      return;
    }
    ScheduledToastNotification notification(doc, deliveryTime);
    notification.Tag(tag);
    if (!plugin->group.empty()) notification.Group(plugin->group);
    createToastNotifier(plugin).AddToSchedule(notification);
  });
  return true;
}

NativeUpdateResult updateNotification(NativePlugin* plugin, int id, NativeStringMap bindings) {
  NativeUpdateResult result = NativeUpdateResult::failed;
  plugin->worker.invoke([plugin, id, bindings, &result] {
    if (!plugin->isReady) return;
    const auto tag = winrt::to_hstring(id);
    const auto data = dataFromMap(bindings);
    const auto notifier = createToastNotifier(plugin);
    const auto updated = plugin->group.empty() ? notifier.Update(data, tag)
                                               : notifier.Update(data, tag, plugin->group);
    result = static_cast<NativeUpdateResult>(updated);
  });
  return result;
}

void cancelAll(NativePlugin* plugin) {
  plugin->worker.post([plugin] {
    if (!plugin->isReady) return;
    if (plugin->hasIdentity) {
      ToastNotificationManager::History().Clear();
    } else {
      ToastNotificationManager::History().Clear(plugin->aumid);
    }
    removeScheduled(plugin, nullptr);
  });
}

void cancelNotification(NativePlugin* plugin, int id) {
  plugin->worker.post([plugin, id] {
    if (!plugin->isReady) return;
    const auto tag = winrt::to_hstring(id);
    try {
      const auto history = ToastNotificationManager::History();
      if (plugin->hasIdentity)
        history.Remove(tag);
      else if (!plugin->group.empty())
        history.Remove(tag, plugin->group, plugin->aumid);
    } catch (winrt::hresult_error&) {
      // Toast not found
    }
    removeScheduled(plugin, &tag);
  });
}

// Returns the ID stored in a tag, or nothing if a different plugin wrote it
std::optional<int> idFromTag(const winrt::hstring& tag) {
  const auto tagStr = winrt::to_string(tag);
  try {
    size_t parsed = 0;
    const auto id = std::stoi(tagStr, &parsed);
    if (parsed != tagStr.size() || std::to_string(id) != tagStr) return std::nullopt;
    return id;
  } catch (const std::exception&) {
    return std::nullopt;
  }
}

static void readToastContent(NativeNotificationDetails& details, const XmlDocument& content) {
  try {
    const auto launch = content.DocumentElement().GetAttribute(L"launch");
    if (!launch.empty()) details.payload = toNativeString(winrt::to_string(launch));
    const auto texts = content.GetElementsByTagName(L"text");
    const auto textAt = [&texts](uint32_t index) -> char* {
      if (index >= texts.Size()) return nullptr;
      const auto text = texts.Item(index).InnerText();
      return text.empty() ? nullptr : toNativeString(winrt::to_string(text));
    };
    details.title = textAt(0);
    details.body = textAt(1);
  } catch (const winrt::hresult_error&) {
  }
}

static int64_t scheduledTimeOf(const ToastNotification&) { return 0; }

static int64_t scheduledTimeOf(const ScheduledToastNotification& notification) {
  return winrt::clock::to_time_t(notification.DeliveryTime());
}

// Toast history can hold tags this plugin did not set; those are skipped. The array
// is published only once complete, so the caller never sees a count without data.
template <typename Notifications>
static NativeNotificationDetails* copyDetails(const Notifications& notifications, int& count) {
  std::vector<NativeNotificationDetails> details;
  for (const auto notification : notifications) {
    const auto id = idFromTag(notification.Tag());
    if (!id) continue;
    NativeNotificationDetails item {};
    item.id = *id;
    try {
      item.scheduledTime = scheduledTimeOf(notification);
      // Read last: it allocates strings, and an exception after this would leak them.
      readToastContent(item, notification.Content());
    } catch (const winrt::hresult_error&) {
      continue;
    }
    details.push_back(item);
  }
  if (details.empty()) return nullptr;
  const auto result = new NativeNotificationDetails[details.size()];
  std::copy(details.begin(), details.end(), result);
  count = static_cast<int>(details.size());
  return result;
}

NativeNotificationDetails* getActiveNotifications(NativePlugin* plugin, int* size) {
  NativeNotificationDetails* out = nullptr;
  int count = 0;
  plugin->worker.invoke([plugin, &out, &count] {
    if (!plugin->isReady) return;
    const auto history = ToastNotificationManager::History();
    out = copyDetails(
      plugin->hasIdentity ? history.GetHistory() : history.GetHistory(plugin->aumid), count
    );
  });
  *size = count;
  return out;
}

NativeNotificationDetails* getPendingNotifications(NativePlugin* plugin, int* size) {
  NativeNotificationDetails* out = nullptr;
  int count = 0;
  plugin->worker.invoke([plugin, &out, &count] {
    if (!plugin->isReady) return;
    out = copyDetails(createToastNotifier(plugin).GetScheduledToastNotifications(), count);
  });
  *size = count;
  return out;
}

void freeDetailsArray(NativeNotificationDetails* ptr, int size) {
  if (ptr == nullptr) return;
  for (int index = 0; index < size; index++) {
    delete[] ptr[index].title;
    delete[] ptr[index].body;
    delete[] ptr[index].payload;
  }
  delete[] ptr;
}

void freeLaunchDetails(NativeLaunchDetails details) {
  if (details.payload != nullptr) delete[] details.payload;
  for (int index = 0; index < details.data.size; index++) {
    const auto pair = details.data.entries[index];
    delete[] pair.key;
    delete[] pair.value;
  }
  if (details.data.entries != nullptr) delete[] details.data.entries;
}
