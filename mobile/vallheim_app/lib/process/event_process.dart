import 'process_step.dart';

/// Пайплайн мероприятия — зеркало `_compute_pipeline` в Odoo.
class EventProcess {
  EventProcess({
    required this.status,
    required this.issueState,
    required this.returnExpected,
  });

  final String status;
  final String? issueState;
  final bool returnExpected;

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

  String? get currentKey {
    if (status == 'draft') return 'confirm';
    if (status == 'confirmed' && !issuedOk) return 'issue';
    if (status == 'confirmed') return 'start';
    if (status == 'active') return 'close';
    if (status == 'closed' && !returnedOk) return 'return';
    return 'settlement';
  }

  ProcessPlan get plan => buildPlan(_steps, currentKey);

  bool get showConfirm => status == 'draft';
  bool get showIssue => status == 'confirmed' && !issuedOk;
  bool get showStart => status == 'confirmed' && issuedOk;
  bool get showClose => status == 'active';
  bool get showReturn => status == 'closed' && issuedOk && !returnedOk;
  bool get showSettlement => status == 'closed' && returnedOk;

  static EventProcess fromEvent(Map<String, dynamic> event, Map<String, dynamic>? issue) {
    return EventProcess(
      status: '${event['status']}',
      issueState: issue == null ? null : '${issue['state']}',
      returnExpected: event['return_expected'] == true,
    );
  }
}
