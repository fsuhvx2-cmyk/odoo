import 'package:flutter/material.dart';

import '../utils/formatters.dart';

Future<Map<String, dynamic>?> showEventPickSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> events,
  String title = 'Выберите мероприятие',
}) {
  if (events.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Нет мероприятий для выбора')),
    );
    return Future.value(null);
  }
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(title, style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: events.length,
                itemBuilder: (_, i) {
                  final e = events[i];
                  final status = '${e['status']}';
                  return ListTile(
                    title: Text('${e['name']}'),
                    subtitle: Text(
                      [
                        e['venue_name'],
                        e['recipient_name'],
                        eventStatusRu(status),
                      ].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                    ),
                    onTap: () => Navigator.pop(ctx, e),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
