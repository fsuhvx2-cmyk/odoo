import 'process_step.dart';

/// Пайплайн единого документа «отпуск + приёмка».
class GoodsDocumentProcess {
  GoodsDocumentProcess({
    required this.state,
    required this.eventStatus,
  });

  final String state;
  final String eventStatus;

  static const _steps = [
    ('issue', 'Отпуск'),
    ('venue', 'На площадке'),
    ('close', 'Закрытие'),
    ('receive', 'Приёмка'),
  ];

  String? get currentKey {
    if (state == 'cancel' || state == 'returned') return null;
    if (state == 'draft') return 'issue';
    if (state == 'issued' || state == 'matched') return 'venue';
    if (state == 'done' && eventStatus != 'closed') return 'close';
    return 'receive';
  }

  ProcessPlan get plan => buildPlan(_steps, currentKey);

  bool get issuePhaseActive => state == 'draft';
  bool get receivePhaseActive =>
      state == 'return_draft' || state == 'return_issued' || state == 'return_matched';
  bool get onVenue => state == 'done' && eventStatus != 'closed';
  bool get completed => state == 'returned';
}
