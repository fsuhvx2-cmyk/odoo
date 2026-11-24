class GoodsDocumentPhase {
  GoodsDocumentPhase({
    required this.empLines,
    required this.adminLines,
    required this.match,
    required this.matchOk,
    required this.canEditEmp,
    required this.canEditAdmin,
    required this.started,
  });

  final List<Map<String, dynamic>> empLines;
  final List<Map<String, dynamic>> adminLines;
  final List<Map<String, dynamic>> match;
  final bool matchOk;
  final bool canEditEmp;
  final bool canEditAdmin;
  final bool started;

  factory GoodsDocumentPhase.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    List<Map<String, dynamic>> lines(String key) {
      final raw = json![key];
      if (raw is! List) return [];
      return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }

    return GoodsDocumentPhase(
      empLines: lines('emp_lines'),
      adminLines: lines('admin_lines'),
      match: lines('match'),
      matchOk: json['match_ok'] == true,
      canEditEmp: json['can_edit_emp'] == true,
      canEditAdmin: json['can_edit_admin'] == true,
      started: json['started'] == true,
    );
  }
}

class GoodsDocumentActions {
  GoodsDocumentActions({
    required this.matchIssue,
    required this.startReceive,
    required this.matchReceive,
    required this.fillReceiveStock,
  });

  final bool matchIssue;
  final bool startReceive;
  final bool matchReceive;
  final bool fillReceiveStock;

  factory GoodsDocumentActions.fromJson(Map<String, dynamic>? json) {
    json ??= {};
    return GoodsDocumentActions(
      matchIssue: json['match_issue'] == true,
      startReceive: json['start_receive'] == true,
      matchReceive: json['match_receive'] == true,
      fillReceiveStock: json['fill_receive_stock'] == true,
    );
  }
}

class GoodsDocument {
  GoodsDocument({
    required this.id,
    required this.name,
    required this.state,
    required this.activePhase,
    required this.eventId,
    required this.eventName,
    required this.eventStatus,
    required this.employeeName,
    required this.amountTotal,
    required this.issue,
    required this.receive,
    required this.actions,
  });

  final int id;
  final String name;
  final String state;
  final String activePhase;
  final int eventId;
  final String eventName;
  final String eventStatus;
  final String employeeName;
  final double amountTotal;
  final GoodsDocumentPhase issue;
  final GoodsDocumentPhase receive;
  final GoodsDocumentActions actions;

  factory GoodsDocument.fromJson(Map<String, dynamic> json) {
    return GoodsDocument(
      id: json['id'] as int,
      name: '${json['name']}',
      state: '${json['state']}',
      activePhase: '${json['active_phase'] ?? 'issue'}',
      eventId: json['event_id'] as int,
      eventName: '${json['event_name']}',
      eventStatus: '${json['event_status']}',
      employeeName: '${json['employee_name']}',
      amountTotal: (json['amount_total'] as num?)?.toDouble() ?? 0,
      issue: GoodsDocumentPhase.fromJson(
        json['issue'] is Map ? Map<String, dynamic>.from(json['issue'] as Map) : null,
      ),
      receive: GoodsDocumentPhase.fromJson(
        json['receive'] is Map ? Map<String, dynamic>.from(json['receive'] as Map) : null,
      ),
      actions: GoodsDocumentActions.fromJson(
        json['actions'] is Map ? Map<String, dynamic>.from(json['actions'] as Map) : null,
      ),
    );
  }
}
