import alarm_kit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // تسجيل intent زر "إيقاف" لمنبهات AlarmKit — يُستدعى قبل أول
    // منبه مجدول. المفتاح بصيغة stop:<prayerKey>:<yyyy-MM-dd>؛
    // عند ضغط "إيقاف" على منبه رنّ، يلغي الـ intent باقي منبهات
    // نفس الصلاة في نفس اليوم فقط (المنطق في
    // StopPrayerAlarmsIntent.swift)، حتى والتطبيق مغلق.
    if #available(iOS 17.0, *) {
      AlarmKitIntents.register { key in
        let parts = key.split(separator: ":")
        guard parts.count == 3, parts[0] == "stop" else { return nil }
        return StopPrayerAlarmsIntent(
          prayerKey: String(parts[1]),
          date: String(parts[2])
        )
      }
    }
    // قناة لفتح صفحة إعدادات التطبيق في إعدادات iOS — تُستخدم عندما
    // تكون الإشعارات مرفوضة، لأن iOS لا يعرض طلب الإذن مرة ثانية.
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "prayer_alarm/settings",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { (call, result) in
        if call.method == "openAppSettings" {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url, options: [:]) { opened in
              result(opened)
            }
          } else {
            result(false)
          }
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
