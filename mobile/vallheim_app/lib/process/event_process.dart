import 'process_step.dart';

/// Пайплайн мероприятия — зеркало `_compute_pipeline` в Odoo.
class EventProcess {
  EventProcess({
    required this.status,
    required this.issueState,
    required this.returnExpected,
    this.settlementStatus,
  });

  final String status;
  final String? issueState;
  final bool returnExpected;
  /// `draft` | `finalized` | null (расчёта ещё нет).
  final String? settlementStatus;

  static const _steps = [
    ('confirm', 'Подтвердить'),
    ('issue', 'Начать отпуск'),
    ('start', 'Идёт'),
    ('close', 'Закрыть'),
    ('return', 'Приёмка товара'),
    ('settlement', 'Расчёт'),
  ];

  bool get issuedOk => issueIsPosted(issueState);
  bool get returnedOk => issueReturnDone(issueState);
  bool get settlementFinalized => settlementStatus == 'finalized';
  bool get pipelineComplete => settlementFinalized;

  String? get currentKey {
    if (status == 'draft') return 'confirm';
    if (status == 'confirmed' && !issuedOk) return 'issue';
    if (status == 'confirmed') return 'start';
    if (status == 'active') return 'close';
    if (status == 'closed' && !returnedOk) return 'return';
    if (status == 'closed' && returnedOk && !settlementFinalized) {
      return 'settlement';
    }
    // Расчёт зафиксирован — все шаги done.
    return null;
  }

  ProcessPlan get plan => buildPlan(_steps, currentKey);

  bool get showConfirm => status == 'draft';
  bool get showIssue => status == 'confirmed' && !issuedOk;
  bool get showStart => status == 'confirmed' && issuedOk;
  bool get showClose => status == 'active';
  bool get showReturn => status == 'closed' && issuedOk && !returnedOk;
  bool get showSettlement =>
      status == 'closed' && returnedOk && !settlementFinalized;

  /// Шаг уже пройден (для подписей FAB «✓»).
  bool stepDone(String key) {
    switch (key) {
      case 'confirm':
        return status != 'draft';
      case 'issue':
        return issuedOk || status == 'active' || status == 'closed';
      case 'start':
        return status == 'active' || status == 'closed';
      case 'close':
        return status == 'closed';
      case 'return':
        return returnedOk;
      case 'settlement':
        return settlementFinalized;
      default:
        return false;
    }
  }

  static EventProcess fromEvent(
    Map<String, dynamic> event,
    Map<String, dynamic>? issue,
  ) {
    final raw = event['settlement_status'];
    final settlementStatus = raw == null || '$raw' == 'null' || '$raw'.isEmpty
        ? null
        : '$raw';
    return EventProcess(
      status: '${event['status']}',
      issueState: issue == null ? null : '${issue['state']}',
      returnExpected: event['return_expected'] == true,
      settlementStatus: settlementStatus,
    );
  }
}
