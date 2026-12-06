import SwiftUI
import WidgetKit

/// حزمة امتداد الويدجت: وظيفتها الوحيدة رسم حالة العدّ التنازلي
/// لمنبهات AlarmKit (الغفوة) على شاشة القفل وفي Dynamic Island.
/// تنبيه الرنين نفسه يرسمه النظام؛ بدون هذا الامتداد قد يُسقِط
/// النظام المنبه.
@main
struct PrayerAlarmWidgetBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOSApplicationExtension 26.0, *) {
      AlarmLiveActivity()
    }
  }
}
