import AlarmKit
import AppIntents
import Foundation

/// ما يحدث عند ضغط "إيقاف" على منبه نظام (AlarmKit) رنّ:
/// يلغي باقي منبهات نفس الصلاة في نفس اليوم فقط — منبهات الغد
/// والصلوات الأخرى تبقى مجدولة، والصلاة نفسها تبقى مفعّلة.
///
/// يعمل حتى والتطبيق مغلق: النظام يشغّل هذا الـ intent في عملية
/// التطبيق عند ضغط الزر. يقرأ سجل المنبهات من UserDefaults (نفس
/// المفتاح الذي يكتبه Dart عبر shared_preferences، ببادئة
/// "flutter.")، ويلغي من AlarmKit كل منبهات تلك الصلاة في ذلك
/// اليوم التي لم يحن وقتها بعد، ثم يحدّث السجل.
/// أي خطأ هنا لا يمنع إيقاف المنبه نفسه — الإلغاء تنظيف إضافي.
///
/// يُستخدم أيضًا من زر "إيقاف" في Live Activity (شاشة القفل
/// والـ Dynamic Island) — مهم لأن شاشة القفل الكاملة للمنبه
/// تختفي نهائيًا إن فتح المستخدم الهاتف بدل ضغط "إيقاف"، فتبقى
/// الـ Live Activity سطح الإيقاف الوحيد من النظام.
///
/// AppIntents متاحة من iOS 16 فقط، بينما هدف Runner هو iOS 15،
/// لذا هذا النوع معلَّم بتوافره.
@available(iOS 16.0, *)
struct StopPrayerAlarmsIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Stop prayer alarms"
  static var openAppWhenRun: Bool = false

  @Parameter(title: "Prayer") var prayerKey: String
  @Parameter(title: "Date") var date: String

  init() {}

  init(prayerKey: String, date: String) {
    self.prayerKey = prayerKey
    self.date = date
  }

  func perform() async throws -> some IntentResult {
    if #available(iOS 26.0, *) {
      cancelRemainingPrayerAlarmsToday(prayerKey: prayerKey, date: date)
    }
    return .result()
  }

  /// إلغاء باقي منبهات AlarmKit لنفس الصلاة في نفس اليوم فقط.
  @available(iOS 26.0, *)
  private func cancelRemainingPrayerAlarmsToday(
    prayerKey: String,
    date: String
  ) {
    let records = readScheduledAlarmsRegistry()
    let now = Date()
    var cancelled = false
    var kept: [[String: Any]] = []
    for record in records {
      guard let id = record["id"] as? String,
            let key = record["prayerKey"] as? String,
            let day = record["date"] as? String,
            let timeString = record["alarmTime"] as? String,
            let alarmTime = parseISODate(timeString)
      else {
        // سجل لا نفهمه — نتركه كما هو ولا نفقده.
        kept.append(record)
        continue
      }
      if key == prayerKey && day == date && alarmTime > now,
         let uuid = UUID(uuidString: id) {
        // منبه AlarmKit (UUID) لنفس الصلاة في نفس اليوم ولم يحن
        // وقته بعد — يُلغى. معرّفات الإشعارات (أرقام) لا يمسّها
        // هذا الـ intent.
        try? AlarmManager.shared.cancel(id: uuid)
        cancelled = true
      } else {
        kept.append(record)
      }
    }
    if cancelled {
      writeScheduledAlarmsRegistry(kept)
    }
  }
}

/// ما يحدث عند ضغط "غفوة" على منبه يرنّ من Live Activity:
/// يغفو المنبه الذي يرنّ الآن (أحدث منبه لنفس الصلاة في نفس اليوم
/// حان وقته) لمدة الغفوة المختارة — عبر countdown في AlarmKit.
/// يُستخدم من زر "غفوة" في Live Activity فقط؛ زر الغفوة في منبه
/// النظام نفسه يتولاه النظام مباشرة.
@available(iOS 16.0, *)
struct SnoozePrayerAlarmIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Snooze prayer alarm"
  static var openAppWhenRun: Bool = false

  @Parameter(title: "Prayer") var prayerKey: String
  @Parameter(title: "Date") var date: String

  init() {}

  init(prayerKey: String, date: String) {
    self.prayerKey = prayerKey
    self.date = date
  }

  func perform() async throws -> some IntentResult {
    if #available(iOS 26.0, *) {
      snoozeRingingPrayerAlarm(prayerKey: prayerKey, date: date)
    }
    return .result()
  }

  @available(iOS 26.0, *)
  private func snoozeRingingPrayerAlarm(prayerKey: String, date: String) {
    let records = readScheduledAlarmsRegistry()
    let now = Date()
    // المنبه الذي يرنّ الآن: أحدث منبه لنفس الصلاة في نفس اليوم
    // حان وقته بالفعل.
    var ringingId: UUID?
    var ringingTime: Date?
    for record in records {
      guard let id = record["id"] as? String,
            let key = record["prayerKey"] as? String,
            let day = record["date"] as? String,
            let timeString = record["alarmTime"] as? String,
            let alarmTime = parseISODate(timeString),
            let uuid = UUID(uuidString: id)
      else { continue }
      if key == prayerKey && day == date && alarmTime <= now,
         (ringingTime == nil || alarmTime > ringingTime!) {
        ringingId = uuid
        ringingTime = alarmTime
      }
    }
    if let ringingId {
      try? AlarmManager.shared.countdown(id: ringingId)
    }
  }
}

// MARK: - سجل المنبهات المشترك

/// قراءة سجل المنبهات المجدولة من UserDefaults — نفس المفتاح الذي
/// يكتبه Dart عبر shared_preferences (ببادئة "flutter.").
private func readScheduledAlarmsRegistry() -> [[String: Any]] {
  guard let raw = UserDefaults.standard.string(
          forKey: "flutter.scheduled_alarms_registry"),
        let data = raw.data(using: .utf8),
        let records = try? JSONSerialization.jsonObject(with: data)
          as? [[String: Any]]
  else { return [] }
  return records
}

private func writeScheduledAlarmsRegistry(_ records: [[String: Any]]) {
  guard let updated = try? JSONSerialization.data(withJSONObject: records),
        let updatedString = String(data: updated, encoding: .utf8)
  else { return }
  UserDefaults.standard.set(
    updatedString,
    forKey: "flutter.scheduled_alarms_registry"
  )
}

/// تحليل تاريخ بصيغة Dart (DateTime.toIso8601String) مثل
/// "2026-12-06T11:55:00.000" — وقت محلي بدون منطقة زمنية.
private func parseISODate(_ string: String) -> Date? {
  for format in ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss"] {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone.current
    formatter.dateFormat = format
    if let date = formatter.date(from: string) {
      return date
    }
  }
  return nil
}
