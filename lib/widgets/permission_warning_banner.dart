import 'package:flutter/material.dart';

import '../services/alarm_engine.dart';

/// تحذير يظهر أعلى الشاشة عندما تكون منبهات التطبيق مغلقة أو لم
/// يُسمح بها بعد — لأن المنبهات عندها لن ترنّ أبدًا.
///
/// - الحالة "لم يُطلب بعد": زر طلب الإذن.
/// - الحالة "مرفوض": زر "فتح إعدادات الآيفون" يفتح صفحة التطبيق في
///   إعدادات iOS (iOS لا يعرض طلب الإذن مرة ثانية أبدًا).
/// - على مسار النظام (iOS 26+) الإذن هو إذن "المنبهات"؛ وعلى
///   المسار الاحتياطي هو إذن "الإشعارات" (وقد يكون صوتها مغلقًا
///   فتظهر المنبهات كبانر صامت).
class PermissionWarningBanner extends StatelessWidget {
  const PermissionWarningBanner({
    super.key,
    required this.status,
    required this.viaAlarmKit,
    required this.onRequestPermission,
    required this.onOpenSettings,
  });

  final AlarmPermissionStatus status;

  /// true = منبهات نظام (AlarmKit)، false = إشعارات احتياطية.
  final bool viaAlarmKit;
  final Future<void> Function() onRequestPermission;
  final Future<void> Function() onOpenSettings;

  @override
  Widget build(BuildContext context) {
    if (status == AlarmPermissionStatus.granted) {
      return const SizedBox.shrink();
    }
    final denied = status == AlarmPermissionStatus.denied;
    final soundOff = status == AlarmPermissionStatus.soundOff;
    final color = denied ? Colors.red : Colors.orange[800]!;
    final title = denied
        ? (viaAlarmKit
              ? 'المنبهات مغلقة — المنبه مش هيرن'
              : 'الإشعارات مغلقة — المنبه مش هيرن')
        : soundOff
            ? 'صوت الإشعارات مغلق — المنبه هيظهر صامت'
            : (viaAlarmKit
                  ? 'لم تسمح بمنبهات النظام بعد — المنبه مش هيرن'
                  : 'لم تسمح بالإشعارات بعد — المنبه مش هيرن');
    final body = denied
        ? (viaAlarmKit
              ? 'منبهات النظام مرفوضة من إعدادات الآيفون، لذلك لن يرنّ '
                  'أي منبه. افتح إعدادات الآيفون وفعّل "المنبهات" لهذا '
                  'التطبيق.'
              : 'الإشعارات مرفوضة من إعدادات الآيفون، لذلك لن يرنّ أي '
                  'منبه. افتح إعدادات الآيفون وفعّل الإشعارات والصوت '
                  'لهذا التطبيق.')
        : soundOff
            ? 'الإشعارات تصل لكن بدون صوت: "الأصوات" مغلقة من '
                'إعدادات الآيفون لهذا التطبيق. افتح الإعدادات '
                'وفعّلها حتى يرنّ المنبه.'
            : (viaAlarmKit
                  ? 'اضغط "اسمح بالمنبهات" حتى يرنّ المنبه قبل الصلاة، '
                      'حتى والهاتف على الوضع الصامت.'
                  : 'اضغط "اسمح بالإشعارات" حتى يرنّ المنبه قبل الصلاة.');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: denied ? const Color(0xFFFDECEA) : const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                soundOff ? Icons.volume_off : Icons.notifications_off,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(body),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton(
              onPressed:
                  (denied || soundOff) ? onOpenSettings : onRequestPermission,
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
              ),
              child: Text(
                (denied || soundOff)
                    ? 'فتح إعدادات الآيفون'
                    : (viaAlarmKit ? 'اسمح بالمنبهات' : 'اسمح بالإشعارات'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
