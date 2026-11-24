import 'process_step.dart';

/// Пайплайн документа выдачи — зеркало `_compute_pipeline` в Odoo.
class IssueProcess {
  IssueProcess({
    required this.state,
    required this.eventStatus,
  });

  final String state;
  final String eventStatus;

  static const _steps = [
    ('issue', 'Отпуск товара'),
    ('venue', 'На площадку'),
    ('close', 'Закрытие'),
    ('receive', 'Приёмка'),
  ];

  String? get currentKey {
    if (state == 'cancel') return null;
    if (state == 'returned') return null;
    if (state == 'draft') return 'issue';
    if (state == 'issued' || state == 'matched') return 'venue';
    if (state == 'done' && eventStatus != 'closed') return 'close';
    return 'receive';
  }

  ProcessPlan get plan => buildPlan(_steps, currentKey);

  bool get canMatchIssue => state == 'draft';
  bool get canStartReceive => state == 'done' && eventStatus == 'closed';
  bool get canMatchReceive =>
      state == 'return_draft' ||
      (state == 'return_matched' || state == 'return_issued');

  bool get canEditEmp =>
      state == 'draft' || state == 'return_draft';

  bool get canEditAdmin =>
      state == 'draft' || state == 'return_draft';

  String get empLinesKey {
    if (state == 'return_draft' ||
        state == 'return_issued' ||
        state == 'return_matched') {
      return 'receive_emp_lines';
    }
    return 'issue_emp_lines';
  }

  String get adminLinesKey {
    if (state == 'return_draft' ||
        state == 'return_issued' ||
        state == 'return_matched') {
      return 'receive_admin_lines';
    }
    return 'issue_admin_lines';
  }

  String get phase => (state == 'return_draft' ||
          state == 'return_issued' ||
          state == 'return_matched')
      ? 'receive'
      : 'issue';

  static IssueProcess fromIssue(Map<String, dynamic> issue, String eventStatus) {
    return IssueProcess(
      state: '${issue['state']}',
      eventStatus: eventStatus,
    );
  }
}
