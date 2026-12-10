import 'package:flutter/foundation.dart';

import 'notification_history_service.dart';
import 'notification_template_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'academic_risk_alert_service.dart';

class StudentNotificationService {
  // signal only, never store cross-account data.
  static final ValueNotifier<int> readRevision = ValueNotifier<int>(0);

  static void _readChanged() {
    readRevision.value++;
  }

  static SupabaseClient get _db => Supabase.instance.client;

  static Future<List<Map<String, dynamic>>> getNotifications({
    bool syncRisk = true,
  }) async {
    if (syncRisk) {
      await AcademicRiskAlertService.sync();
    }
    final normal = await _db
        .from('Notification')
        .select(
          'NotificationID,StudentID,TemplateID,Type,Message,'
          'ScheduledTime,SentStatus,ReadStatus',
        )
        .eq('SentStatus', 'Sent')
        .order('ScheduledTime', ascending: false);

    
    final meta = await NotificationTemplateService.get('inbox-meta');
    final titles = meta['Titles'] as Map;
    final recovery = (meta['Recovery'] as List).whereType<Map>();

    final result = <Map<String, dynamic>>[
      for (final item in normal)
        {
          ...Map<String, dynamic>.from(item),
          'Title': titles[item['TemplateID'].toString()],
          'Message': NotificationTemplateService.plain(item['Message']),
        },

      for (final item in recovery)
        {
          'NotificationID': -(item['NoticeID'] as int),
          'StudentID': item['StudentID'],
          'Type': 'Study Recovery',
          'RecoverySessionID': item['SessionID'],
          'RecoveryKind': item['Kind'],

          'Title': item['Title'],
          'Message': item['Body'],
          'ScheduledTime': item['CreatedAt'],
          'SentStatus': 'Sent',
          'ReadStatus': item['ReadStatus'],
        },
    ];

    result.addAll(await NotificationHistoryService.rows());

    result.sort(
      (a, b) => DateTime.parse(
        b['ScheduledTime'].toString(),
      ).compareTo(DateTime.parse(a['ScheduledTime'].toString())),
    );

    return result;
  }

  
  
  static Future<int> unreadCount() async {
    final rows = await getNotifications(syncRisk: false);
    return rows.where((row) => row['ReadStatus'] != true).length;
  }

  static Future<int> cloudUnreadCount() async {
    // Exact count only: no message downloads and no risk recalculation.
    // Existing authenticated Supabase client and RLS remain in force.
    final counts = await Future.wait<int>([
      _db
          .from('Notification')
          .count(CountOption.exact)
          .eq('SentStatus', 'Sent')
          .or('ReadStatus.is.null,ReadStatus.eq.false'),
      _db
          .from('StudyRecoveryNotice')
          .count(CountOption.exact)
          .or('ReadStatus.is.null,ReadStatus.eq.false'),
    ]);
    return counts[0] + counts[1];
  }

  static Future<void> markRead(int notificationId) async {
    if (notificationId < 0) {
      final rows = await _db
          .from('StudyRecoveryNotice')
          .update({'ReadStatus': true})
          .eq('NoticeID', -notificationId)
          .select('ReadStatus');
      if (rows.isEmpty || rows.first['ReadStatus'] != true) {
        throw StateError('Notification read status was not saved.');
      }
    } else {
      final rows = await _db
          .from('Notification')
          .update({'ReadStatus': true})
          .eq('NotificationID', notificationId)
          .select('ReadStatus');
      if (rows.isEmpty || rows.first['ReadStatus'] != true) {
        throw StateError('Notification read status was not saved.');
      }
    }
    _readChanged();
  }

  static Future<void> markAllRead() async {
    await NotificationHistoryService.markAllRead();
    // These are separate tables. Notify even if the second write fails
    // after the first succeeds, so the badge reflects the actual database.
    var changed = false;
    try {
      await _db
          .from('Notification')
          .update({'ReadStatus': true})
          .or('ReadStatus.is.null,ReadStatus.eq.false')
          .eq('SentStatus', 'Sent');
      changed = true;
      await _db
          .from('StudyRecoveryNotice')
          .update({'ReadStatus': true})
          .or('ReadStatus.is.null,ReadStatus.eq.false');
    } finally {
      if (changed) {
        _readChanged();
      }
    }
  }
}
