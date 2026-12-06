import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api/odoo_client.dart';
import '../process/process_screen_mixin.dart';
import '../widgets/event_title_search_sheet.dart';

class EventCreateScreen extends StatefulWidget {
  const EventCreateScreen({super.key, required this.api});

  final VallheimApi api;

  static Future<Map<String, dynamic>?> open(BuildContext context, VallheimApi api) {
    return Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => EventCreateScreen(api: api)),
    );
  }

  @override
  State<EventCreateScreen> createState() => _EventCreateScreenState();
}

class _EventCreateScreenState extends State<EventCreateScreen> with ProcessScreenMixin {
  List<Map<String, dynamic>> employees = [];

  Map<String, dynamic>? titlePick;
  Map<String, dynamic>? cityPick;
  Map<String, dynamic>? venuePick;
  Map<String, dynamic>? organizerPick;
  int? recipientId;
  DateTime dateFrom = DateTime.now();
  DateTime dateTo = DateTime.now();
  int tableCount = 1;
  String applicationStatus = 'none';
  String rentPaidBy = 'pending';
  double rentAmount = 0;
  double goodsSharePercent = 60;
  double cardFeePercent = 0;
  final notes = TextEditingController();
  final shareCtrl = TextEditingController(text: '60');
  final cardFeeCtrl = TextEditingController(text: '0');
  bool loading = true;

  static const _appStatuses = {
    'none': '—',
    'idea': 'Идея',
    'need_register': 'Зарегаться',
    'application_sent': 'Заявка отправлена',
    'waiting': 'Ждём',
    'confirmed': 'Подтверждено',
    'rejected': 'Отказ',
  };

  static const _rentPaidBy = {
    'pending': 'Не решено',
    'employee': 'Сотрудник',
    'branch_manager': 'Директор филиала',
    'free': 'Бесплатно',
  };

  @override
  void initState() {
    super.initState();
    _loadRefs();
  }

  @override
  void dispose() {
    notes.dispose();
    shareCtrl.dispose();
    cardFeeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRefs() async {
    try {
      final e = await widget.api.employeeList();
      setState(() {
        employees = e;
        recipientId = e.isNotEmpty ? e.first['id'] as int : null;
      });
    } on ApiException catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.message)));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _pickTitle() async {
    final pick = await showEventTitleSearch(context: context, api: widget.api);
    if (pick != null) setState(() => titlePick = pick);
  }

  Future<void> _pickCity() async {
    final pick = await showCatalogSearch(
      context: context,
      title: 'Город',
      hint: 'Поиск или новый город…',
      allowCreate: true,
      search: (q) => widget.api.cityList(search: q),
    );
    if (pick == null) return;
    if (pick['is_new'] == true) {
      final created = await runProcessResult(
        () => widget.api.cityCreate({'name': '${pick['name']}'}),
      );
      if (created != null) {
        setState(() {
          cityPick = created;
          venuePick = null;
        });
      }
    } else {
      setState(() {
        cityPick = pick;
        venuePick = null;
      });
    }
  }

  Future<void> _pickVenue() async {
    final cityId = cityPick?['id'] as int?;
    if (cityId == null || cityId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала выберите город')),
      );
      return;
    }
    final pick = await showCatalogSearch(
      context: context,
      title: 'Площадка',
      hint: 'Поиск или новая площадка…',
      allowCreate: true,
      search: (q) => widget.api.venueList(cityId: cityId, search: q),
      subtitle: (row) => '${row['city_name'] ?? row['city'] ?? ''}',
    );
    if (pick == null) return;
    if (pick['is_new'] == true) {
      final created = await runProcessResult(
        () => widget.api.venueCreate({
          'name': '${pick['name']}',
          'city_id': cityId,
        }),
      );
      if (created != null) setState(() => venuePick = created);
    } else {
      setState(() => venuePick = pick);
    }
  }

  Future<void> _pickOrganizer() async {
    final pick = await showCatalogSearch(
      context: context,
      title: 'Организатор',
      hint: 'Поиск организатора…',
      allowCreate: true,
      search: (q) => widget.api.organizerList(search: q),
      subtitle: (row) => '${row['code']}',
    );
    if (pick == null) return;
    if (pick['is_new'] == true) {
      final created = await runProcessResult(
        () => widget.api.organizerCreate({'name': '${pick['name']}'}),
      );
      if (created != null) setState(() => organizerPick = created);
    } else {
      setState(() => organizerPick = pick);
    }
  }

  Future<void> _pickDate({required bool from}) async {
    final initial = from ? dateFrom : dateTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null) return;
    setState(() {
      if (from) {
        dateFrom = picked;
        if (dateTo.isBefore(dateFrom)) dateTo = dateFrom;
      } else {
        dateTo = picked;
        if (dateFrom.isAfter(dateTo)) dateFrom = dateTo;
      }
    });
  }

  Future<void> _save() async {
    final cityId = cityPick?['id'] as int?;
    final venueId = venuePick?['id'] as int?;
    if (titlePick == null || cityId == null || venueId == null || recipientId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Заполните название, город, площадку и получателя')),
      );
      return;
    }
    final fmt = DateFormat('yyyy-MM-dd');
    final values = <String, dynamic>{
      'city_id': cityId,
      'venue_id': venueId,
      'date_from': fmt.format(dateFrom),
      'date_to': fmt.format(dateTo),
      'recipient_id': recipientId,
      'table_count': tableCount,
      'application_status': applicationStatus,
      'rent_paid_by': rentPaidBy,
      'rent_amount': rentAmount,
      'goods_share_percent': goodsSharePercent,
      'card_fee_percent': cardFeePercent,
      'notes': notes.text.trim(),
    };
    if (titlePick!['is_new'] == true || (titlePick!['id'] as int? ?? 0) == 0) {
      values['title_name'] = '${titlePick!['name']}';
    } else {
      values['title_id'] = titlePick!['id'];
    }
    if (organizerPick != null && (organizerPick!['id'] as int? ?? 0) > 0) {
      values['organizer_id'] = organizerPick!['id'];
    }

    final result = await runProcessResult(() => widget.api.eventCreate(values));
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Мероприятие создано')),
      );
      Navigator.pop(context, result);
    }
  }

  Widget _pickTile({
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd.MM.yyyy');
    return Scaffold(
      appBar: AppBar(title: const Text('Новое мероприятие')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _pickTile(
                  title: 'Название',
                  subtitle: titlePick == null ? 'Выберите или создайте' : '${titlePick!['name']}',
                  onTap: _pickTitle,
                ),
                const SizedBox(height: 4),
                _pickTile(
                  title: 'Город',
                  subtitle: cityPick == null ? 'Выберите или создайте' : '${cityPick!['name']}',
                  onTap: _pickCity,
                ),
                const SizedBox(height: 4),
                _pickTile(
                  title: 'Площадка',
                  subtitle: venuePick == null
                      ? (cityPick == null ? 'Сначала город' : 'Выберите или создайте')
                      : '${venuePick!['name']}',
                  onTap: _pickVenue,
                ),
                const SizedBox(height: 4),
                _pickTile(
                  title: 'Организатор',
                  subtitle: organizerPick == null ? 'Не выбран' : '${organizerPick!['name']}',
                  onTap: _pickOrganizer,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: recipientId,
                  decoration: const InputDecoration(labelText: 'Получатель'),
                  items: employees
                      .map((e) => DropdownMenuItem(value: e['id'] as int, child: Text('${e['name']}')))
                      .toList(),
                  onChanged: (v) => setState(() => recipientId = v),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Дата с'),
                  subtitle: Text(fmt.format(dateFrom)),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: () => _pickDate(from: true),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Дата по'),
                  subtitle: Text(fmt.format(dateTo)),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: () => _pickDate(from: false),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Столов'),
                    const SizedBox(width: 16),
                    DropdownButton<int>(
                      value: tableCount,
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('1')),
                        DropdownMenuItem(value: 2, child: Text('2')),
                        DropdownMenuItem(value: 3, child: Text('3')),
                      ],
                      onChanged: (v) => setState(() => tableCount = v ?? 1),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: applicationStatus,
                  decoration: const InputDecoration(labelText: 'Статус заявки'),
                  items: _appStatuses.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => applicationStatus = v ?? 'none'),
                ),
                const SizedBox(height: 12),
                TextField(
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Аренда, ₽'),
                  onChanged: (v) => rentAmount = double.tryParse(v.replaceAll(',', '.')) ?? 0,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: rentPaidBy,
                  decoration: const InputDecoration(labelText: 'Кто платит аренду'),
                  items: _rentPaidBy.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => rentPaidBy = v ?? 'pending'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: shareCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Доля ТО к расчёту, %'),
                  onChanged: (v) => goodsSharePercent = double.tryParse(v.replaceAll(',', '.')) ?? 60,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cardFeeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Комиссия терминала, %',
                    helperText: 'От суммы карты, уходит директору',
                  ),
                  onChanged: (v) => cardFeePercent = double.tryParse(v.replaceAll(',', '.')) ?? 0,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notes,
                  decoration: const InputDecoration(labelText: 'Заметки'),
                  maxLines: 3,
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: _save, child: const Text('Создать')),
              ],
            ),
    );
  }
}
