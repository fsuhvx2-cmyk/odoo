import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../models/app_profile.dart';
import '../screens/admin_screen.dart';
import '../screens/event_list_screen.dart';
import '../screens/employee_list_screen.dart';
import '../screens/home_screen.dart';
import '../screens/inventory_screen.dart';
import '../screens/issue_list_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/organizer_list_screen.dart';
import '../screens/settlement_list_screen.dart';
import '../shell/vallheim_destination.dart';
import '../widgets/shell/shell_app_bar.dart';
import '../widgets/shell/vallheim_drawer.dart';

class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.api,
    required this.boot,
    required this.onLogout,
  });

  final VallheimApi api;
  final Map<String, dynamic> boot;
  final VoidCallback onLogout;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  VallheimDestination _destination = VallheimDestination.home;
  Map<String, dynamic>? _dashboard;

  late final AppProfile _profile = AppProfile.fromBoot(widget.boot);

  @override
  void initState() {
    super.initState();
    _refreshCounts();
  }

  Future<void> _refreshCounts() async {
    try {
      final d = await widget.api.dashboard();
      if (mounted) setState(() => _dashboard = d);
    } catch (_) {}
  }

  void _selectDestination(VallheimDestination destination) {
    Navigator.of(context).pop();
    setState(() => _destination = destination);
    if (destination == VallheimDestination.home) {
      _refreshCounts();
    }
  }

  Widget _buildBody() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final offset = Tween<Offset>(begin: const Offset(0.03, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: KeyedSubtree(
        key: ValueKey(_destination),
        child: switch (_destination) {
          VallheimDestination.home => HomeScreen(api: widget.api, profile: _profile),
          VallheimDestination.events => EventListScreen(
              api: widget.api,
              profile: _profile,
              embedded: true,
            ),
          VallheimDestination.issues => IssueListScreen(
              api: widget.api,
              profile: _profile,
              embedded: true,
            ),
          VallheimDestination.employees => EmployeeListScreen(
              api: widget.api,
              embedded: true,
            ),
          VallheimDestination.inventory => InventoryScreen(
              api: widget.api,
              embedded: true,
            ),
          VallheimDestination.organizers => OrganizerListScreen(
              api: widget.api,
              embedded: true,
            ),
          VallheimDestination.settlements => SettlementListScreen(
              api: widget.api,
              embedded: true,
            ),
          VallheimDestination.admin => AdminScreen(
              api: widget.api,
              embedded: true,
            ),
          VallheimDestination.settings => SettingsScreen(
              profile: _profile,
              onLogout: widget.onLogout,
              embedded: true,
            ),
        },
      ),
    );
  }

  int _n(String key) => (_dashboard?[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final openIssues = _profile.isStaff ? _n('my_open_issues') : _n('open_issues');
    final myEvents = _n('my_events');
    final employees = _n('employees');
    final openPickings = _n('open_pickings');
    final organizers = _n('organizers');

    return Scaffold(
      appBar: ShellAppBar(
        title: _destination.title(_profile),
        actions: [
          IconButton(
            onPressed: _refreshCounts,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      drawer: VallheimDrawer(
        profile: _profile,
        selected: _destination,
        onSelect: _selectDestination,
        openIssues: openIssues,
        myEvents: myEvents,
        employees: employees,
        openPickings: openPickings,
        organizers: organizers,
      ),
      body: _buildBody(),
    );
  }
}
