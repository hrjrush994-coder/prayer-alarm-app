import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

/// The countdown of an alarm_kit timer on the lock screen and in the Dynamic
/// Island. A starting point: the system draws the ringing alert itself, this
/// extension draws the countdown and the paused state.
///
/// Add it to the extension's `WidgetBundle`:
///
/// ```swift
/// if #available(iOSApplicationExtension 26.0, *) {
///   AlarmLiveActivity()
/// }
/// ```
///
/// أزرار "إيقاف" و"غفوة" في حالة الرنين (والإيقاف في حالة الغفوة):
/// شاشة القفل الكاملة للمنبه تظهر مرة واحدة فقط وتختفي نهائيًا إن
/// فتح المستخدم الهاتف بدل ضغط "إيقاف" — فتبقى الـ Live Activity
/// (شاشة القفل + Dynamic Island) سطح الإيقاف الوحيد من النظام.
/// زر "إيقاف" يلغي باقي منبهات نفس الصلاة في نفس اليوم فقط
/// (StopPrayerAlarmsIntent)، وزر "غفوة" يغفو المنبه الذي يرنّ
/// (SnoozePrayerAlarmIntent).
@available(iOS 26.0, *)
struct AlarmLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AlarmAttributes<AlarmKitMetadata>.self) { context in
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text(title(context))
            .font(.headline)
          Spacer()
          clock(context.state)
            .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(context.attributes.tintColor)
        }
        actionButtons(context)
      }
      .padding()
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(title(context)).font(.headline)
        }
        DynamicIslandExpandedRegion(.trailing) {
          clock(context.state)
            .font(.title2.monospacedDigit())
            .foregroundStyle(context.attributes.tintColor)
        }
        DynamicIslandExpandedRegion(.bottom) {
          actionButtons(context)
        }
      } compactLeading: {
        Image(systemName: "timer").foregroundStyle(context.attributes.tintColor)
      } compactTrailing: {
        clock(context.state)
          .monospacedDigit()
          .frame(maxWidth: 52)
          .foregroundStyle(context.attributes.tintColor)
      } minimal: {
        Image(systemName: "timer").foregroundStyle(context.attributes.tintColor)
      }
    }
  }

  private func title(_ context: ActivityViewContext<AlarmAttributes<AlarmKitMetadata>>)
    -> LocalizedStringResource
  {
    let presentation = context.attributes.presentation
    switch context.state.mode {
    case .paused: return presentation.paused?.title ?? presentation.alert.title
    case .countdown: return presentation.countdown?.title ?? presentation.alert.title
    default: return presentation.alert.title
    }
  }

  @ViewBuilder
  private func clock(_ state: AlarmPresentationState) -> some View {
    switch state.mode {
    case .countdown(let countdown):
      Text(timerInterval: Date.now...countdown.fireDate, countsDown: true)
    case .paused(let paused):
      Text(
        Duration.seconds(paused.totalCountdownDuration - paused.previouslyElapsedDuration),
        format: .time(pattern: .minuteSecond))
    default:
      Text(verbatim: "0:00")
    }
  }

  /// أزرار الإيقاف/الغفوة: في حالة الرنين (alerting) الاثنان معًا،
  /// وفي حالتي الغفوة (countdown) والإيقاف المؤقت (paused) زر
  /// "إيقاف" فقط لإلغاء باقي منبهات نفس الصلاة في نفس اليوم.
  @ViewBuilder
  private func actionButtons(
    _ context: ActivityViewContext<AlarmAttributes<AlarmKitMetadata>>
  ) -> some View {
    switch context.state.mode {
    case .alerting:
      HStack(spacing: 12) {
        stopButton(context)
        snoozeButton(context)
      }
    case .countdown, .paused:
      stopButton(context)
    default:
      EmptyView()
    }
  }

  private func stopButton(
    _ context: ActivityViewContext<AlarmAttributes<AlarmKitMetadata>>
  ) -> some View {
    Button(
      intent: StopPrayerAlarmsIntent(
        prayerKey: prayerKind(context),
        date: todayKey()
      )
    ) {
      Label("إيقاف", systemImage: "stop.fill")
    }
    .buttonStyle(.borderedProminent)
    .tint(.red)
  }

  private func snoozeButton(
    _ context: ActivityViewContext<AlarmAttributes<AlarmKitMetadata>>
  ) -> some View {
    Button(
      intent: SnoozePrayerAlarmIntent(
        prayerKey: prayerKind(context),
        date: todayKey()
      )
    ) {
      Label("غفوة", systemImage: "bell.slash")
    }
    .buttonStyle(.bordered)
  }

  /// مفتاح الصلاة من بيانات المنبه (metadata.kind) — يحدد أي
  /// صلاة تُلغى باقي منبهاتها عند "إيقاف".
  private func prayerKind(
    _ context: ActivityViewContext<AlarmAttributes<AlarmKitMetadata>>
  ) -> String {
    context.attributes.metadata?.kind ?? ""
  }

  /// تاريخ اليوم بصيغة yyyy-MM-dd — المنبه يرنّ اليوم، فتاريخ
  /// الإلغاء هو اليوم نفسه.
  private func todayKey() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone.current
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: Date())
  }
}
