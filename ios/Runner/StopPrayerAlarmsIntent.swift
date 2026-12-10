import AlarmKit
import AppIntents
import Foundation

/// ما يحدث عند ضغط "إيقاف" على منبه نظام (AlarmKit) رنّ:
/// يوقف المنبه الذي يرنّ الآن أولًا، ثم يلغي باقي منبهات نفس
/// الصلاة في نفس اليوم فقط — منبهات الغد والصلوات الأخرى تبقى
/// مجدولة، والصلاة نفسها تبقى مفعّلة.
///
/// إصلاح Dynamic Island (v1.0.7): النسخ السابقة كانت تلغي
/// المنبهات المقبلة فقط ولا توقف المنبه الذي يرنّ — فكان المنبه
/// يستمر في الرنين وتبقى Live Activity (شاشة القفل والـ Dynamic
/// Island) ثابتة فوق بلا زر يعمل، والضغط عليها يفتح التطبيق
/// فقط. الآن زر "إيقاف" يوقف المنبه الرنّان نفسه فينتهي الـ
/// Live Activity ويختفي مؤشر الـ Dynamic Island.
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
      // أوقف المنبه الرنّان أولًا حتى ينتهي Live Activity ويختفي
      // مؤشر Dynamic Island، ثم ألغِ باقي منبهات الصلاة اليوم.
      let ringingId = stopRingingPrayerAlarm(
        prayerKey: prayerKey,
        date: date
      )
      cancelRemainingPrayerAlarmsToday(
        prayerKey: prayerKey,
        date: date,
        excluding: ringingId
      )
    }
    return .result()
  }

  /// إيقاف المنبه الذي يرنّ الآن (أحدث منبه لنفس الصلاة في نفس
  /// اليوم حان وقته) — يعيد معرّفه إن وُجد، وإلا nil.
  /// بدون هذه الخطوة يبقى المنبه يرنّ وتبقى Live Activity ثابتة
  /// في Dynamic Island حتى بعد ضغط "إيقاف" من هناك.
  @available(iOS 26.0, *)
  private func stopRingingPrayerAlarm(
    prayerKey: String,
    date: String
  ) -> UUID? {
    guard let ringingId = findRingingAlarmId(
      prayerKey: prayerKey,
      date: date
    ) else { return nil }
    try? AlarmManager.shared.stop(id: ringingId)
    return ringingId
  }

  /// إلغاء باقي منبهات AlarmKit لنفس الصلاة في نفس اليوم فقط.
  /// [excluding] هو المنبه الرنّان الذي أُوقف للتو — يُحذف سجله
  /// أيضًا لأنه انتهى.
  @available(iOS 26.0, *)
  private func cancelRemainingPrayerAlarmsToday(
    prayerKey: String,
    date: String,
    excluding: UUID? = nil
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
      if let excluding, let uuid = UUID(uuidString: id), uuid == excluding {
        // المنبه الرنّان الذي أُوقف — سجله انتهى، لا يُحفَظ.
        cancelled = true
      } else if key == prayerKey && day == date && alarmTime > now,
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

/// ما يحدث عند ضغط "استمرار" على منبه يرنّ (زر Live Activity
/// الثالث، موافقة يوسف 2026-12-10): يوقف المنبه الذي يرنّ فقط،
/// من غير إعادة رنين ومن غير إلغاء باقي منبهات نفس الصلاة في
/// نفس اليوم — فهي تكمل في مواعيدها المجدولة عادي.
@available(iOS 16.0, *)
struct ContinuePrayerAlarmIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Continue prayer alarms"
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
      if let ringingId = findRingingAlarmId(
        prayerKey: prayerKey,
        date: date
      ) {
        try? AlarmManager.shared.stop(id: ringingId)
        removeRecordFromRegistry(ringingId)
      }
    }
    return .result()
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
    if let ringingId = findRingingAlarmId(prayerKey: prayerKey, date: date) {
      try? AlarmManager.shared.countdown(id: ringingId)
    }
  }
}

// MARK: - سجل المنبهات المشترك

/// المنبه الذي يرنّ الآن: أحدث منبه AlarmKit (UUID) لنفس الصلاة
/// في نفس اليوم حان وقته بالفعل. يُستخدم من أزرار "إيقاف"
/// و"غفوة" و"استمرار" — فهي كلها تعمل على المنبه الرنّان نفسه.
@available(iOS 26.0, *)
private func findRingingAlarmId(
  prayerKey: String,
  date: String
) -> UUID? {
  let records = readScheduledAlarmsRegistry()
  let now = Date()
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
  return ringingId
}

/// حذف سجل منبه واحد من السجل (بعد إيقافه) — يُترك باقي السجل
/// كما هو.
private func removeRecordFromRegistry(_ id: UUID) {
  let records = readScheduledAlarmsRegistry()
  let kept = records.filter { record in
    guard let recordId = record["id"] as? String,
          let uuid = UUID(uuidString: recordId)
    else { return true }
    return uuid != id
  }
  if kept.count != records.count {
    writeScheduledAlarmsRegistry(kept)
  }
}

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
