import 'package:supabase_flutter/supabase_flutter.dart';
import 'academic_risk_alert_service.dart';

class StudentNotificationService {
  static SupabaseClient get _db => Supabase.instance.client;

  static Future<List<Map<String, dynamic>>> getNotifications() async {
    await AcademicRiskAlertService.sync();
    final normal = await _db
        .from('Notification')
        .select(
          'NotificationID,StudentID,Type,Message,'
          'ScheduledTime,SentStatus,ReadStatus',
        )
        .eq('SentStatus', 'Sent')
        .order('ScheduledTime', ascending: false);

    final recovery = await _db
        .from('StudyRecoveryNotice')
        .select()
        .order('CreatedAt', ascending: false);

    final result = <Map<String, dynamic>>[
      for (final item in normal) Map<String, dynamic>.from(item),

      for (final item in recovery)
        {
          'NotificationID': -(item['NoticeID'] as int),
          'StudentID': item['StudentID'],
          'Type': 'Study Recovery',
          'RecoverySessionID': item['SessionID'],
          'RecoveryKind': item['Kind'],

          'Message': item['Message'],
          'ScheduledTime': item['CreatedAt'],
          'SentStatus': 'Sent',
          'ReadStatus': item['ReadStatus'],
        },
    ];

    result.sort(
      (a, b) => b['ScheduledTime'].toString().compareTo(
        a['ScheduledTime'].toString(),
      ),
    );

    return result;
  }

  static Future<int> unreadCount() async {
    final rows = await getNotifications();

    return rows.where((row) => row['ReadStatus'] != true).length;
  }

  static Future<void> markRead(int notificationId) async {
    if (notificationId < 0) {
      await _db
          .from('StudyRecoveryNotice')
          .update({'ReadStatus': true})
          .eq('NoticeID', -notificationId);
      return;
    }

    await _db
        .from('Notification')
        .update({'ReadStatus': true})
        .eq('NotificationID', notificationId);
  }

  static Future<void> markAllRead() async {
    await _db
        .from('Notification')
        .update({'ReadStatus': true})
        .eq('ReadStatus', false)
        .eq('SentStatus', 'Sent');

    await _db
        .from('StudyRecoveryNotice')
        .update({'ReadStatus': true})
        .eq('ReadStatus', false);
  }
}
