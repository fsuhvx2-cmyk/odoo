class AppProfile {
  AppProfile({
    required this.user,
    required this.company,
    required this.roles,
    required this.persona,
    required this.menus,
  });

  final Map<String, dynamic> user;
  final Map<String, dynamic> company;
  final Map<String, dynamic> roles;
  final String persona;
  final Map<String, dynamic> menus;

  factory AppProfile.fromBoot(Map<String, dynamic> boot) {
    return AppProfile(
      user: Map<String, dynamic>.from(boot['user'] as Map),
      company: Map<String, dynamic>.from(boot['company'] as Map),
      roles: Map<String, dynamic>.from(boot['roles'] as Map? ?? {}),
      persona: boot['persona']?.toString() ?? 'seller',
      menus: Map<String, dynamic>.from(boot['menus'] as Map? ?? {}),
    );
  }

  factory AppProfile.fromRoles(Map<String, dynamic> roles) {
    final admin = roles['admin'] == true;
    final warehouse = roles['warehouse'] == true;
    return AppProfile(
      user: const {},
      company: const {},
      roles: roles,
      persona: admin ? 'admin' : warehouse ? 'warehouse' : 'seller',
      menus: {
        'employees': admin || warehouse,
        'inventory': admin || warehouse,
        'organizers': admin || warehouse,
      },
    );
  }

  bool get isAdmin => roles['admin'] == true;
  bool get isWarehouse => roles['warehouse'] == true;
  bool get isSeller => roles['seller'] == true;

  bool get isStaff => persona == 'seller' && !isWarehouse && !isAdmin;
  bool get isWhPersona => persona == 'warehouse' || (isWarehouse && !isAdmin);
  bool get isDirector => isAdmin;

  /// Директор — кнопки подтвердить, идёт, закрыть, расчёт (как group_admin в Odoo).
  bool get canManageEventPipeline => isDirector;

  /// Склад + директор — начать отпуск, приёмка (как group_warehouse + admin).
  bool get canManageIssueOps => isDirector || isWarehouse;

  String get personaLabel => switch (persona) {
        'admin' => 'Директор',
        'warehouse' => 'Склад',
        _ => 'Сотрудник',
      };

  /// Расчёты в Odoo — полный доступ у директора.
  bool get showSettlements => isDirector;

  /// Приложение Odoo «Сотрудники» (/odoo/employees).
  bool get showEmployees => menus['employees'] == true;

  /// Приложение Odoo «Склад» (/odoo/inventory).
  bool get showInventory => menus['inventory'] == true;

  bool get showOrganizers => menus['organizers'] == true;

  /// Номенклатура и профили — только директор.
  bool get showAdmin => isDirector;

  String get eventsMenuTitle => 'Мероприятия';
  String get issuesMenuTitle => 'Выдача и приёмка';
}
