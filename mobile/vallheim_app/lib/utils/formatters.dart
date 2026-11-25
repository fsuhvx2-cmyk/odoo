import 'package:intl/intl.dart';

final money = NumberFormat.currency(locale: 'ru_RU', symbol: '₽', decimalDigits: 0);
final grams = NumberFormat('#,##0.###', 'ru_RU');
final gramsInt = NumberFormat('#,##0', 'ru_RU');

int toGramsInt(num value) => value.round();

/// «Название ЯР0001» — одинаковые названия различаются номером.
String eventLabel(Map<String, dynamic> event) {
  final label = '${event['label'] ?? ''}'.trim();
  if (label.isNotEmpty && label != 'null') return label;
  final name = '${event['name'] ?? ''}'.trim();
  final code = '${event['code'] ?? ''}'.trim();
  if (code.isEmpty || code == '/' || code == 'null') return name;
  if (name.isEmpty) return code;
  return '$name $code';
}

String eventStatusRu(String? s) => switch (s) {
      'draft' => 'Черновик',
      'confirmed' => 'Подтверждено',
      'active' => 'Идёт',
      'closed' => 'Закрыто',
      _ => s ?? '',
    };

String issueStateRu(String? s) => switch (s) {
      'draft' => 'Отпуск',
      'issued' || 'matched' => 'Сверен',
      'done' => 'На площадке',
      'return_draft' || 'return_issued' => 'Приёмка',
      'return_matched' => 'Приёмка сверена',
      'returned' => 'На складе',
      'cancel' => 'Отменено',
      _ => s ?? '',
    };

String matchFailMessage(List<Map<String, dynamic>> _, String label) {
  return '$label не сверена';
}

String matchStatusRu(String? s) => switch (s) {
      'ok' => 'ок',
      'missing' => 'нет у сотрудника',
      'extra' => 'нет у склада',
      'mismatch' => 'вес не совпал',
      _ => s ?? '',
    };

String pickingStateRu(String? s) => switch (s) {
      'draft' => 'Черновик',
      'waiting' => 'Ожидание',
      'confirmed' => 'Подтверждено',
      'assigned' => 'Назначено',
      'done' => 'Проведено',
      'cancel' => 'Отменено',
      _ => s ?? '',
    };
