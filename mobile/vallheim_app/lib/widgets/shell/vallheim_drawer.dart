import 'package:flutter/material.dart';

import '../../app/app_branding.dart';
import '../../models/app_profile.dart';
import '../../shell/vallheim_destination.dart';

/// Боковое меню: пункты скроллятся и уплотняются под высоту экрана.
class VallheimDrawer extends StatelessWidget {
  const VallheimDrawer({
    super.key,
    required this.profile,
    required this.selected,
    required this.onSelect,
    this.openIssues = 0,
    this.myEvents = 0,
    this.employees = 0,
    this.openPickings = 0,
    this.organizers = 0,
  });

  final AppProfile profile;
  final VallheimDestination selected;
  final ValueChanged<VallheimDestination> onSelect;
  final int openIssues;
  final int myEvents;
  final int employees;
  final int openPickings;
  final int organizers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final userName = profile.user['name']?.toString() ?? '';
    final media = MediaQuery.of(context);
    final h = media.size.height - media.padding.vertical;
    // Короткие экраны / большой системный UI — компактные плитки без подписей.
    final compact = h < 640;
    final dense = h < 560;
    final headerH = dense ? 96.0 : (compact ? 120.0 : 152.0);

    final navTiles = <Widget>[
      _DrawerNavTile(
        icon: Icons.home_rounded,
        title: 'Главное',
        compact: compact,
        selected: selected == VallheimDestination.home,
        onTap: () => onSelect(VallheimDestination.home),
      ),
      _DrawerNavTile(
        icon: Icons.event_rounded,
        title: 'Мероприятия',
        subtitle: !compact && profile.isStaff && myEvents > 0 ? '$myEvents активных' : null,
        badge: profile.isStaff && myEvents > 0 ? myEvents : null,
        compact: compact,
        selected: selected == VallheimDestination.events,
        onTap: () => onSelect(VallheimDestination.events),
      ),
      _DrawerNavTile(
        icon: Icons.inventory_2_outlined,
        title: 'Выдача и приёмка',
        subtitle: !compact && openIssues > 0 ? '$openIssues открытых' : null,
        badge: openIssues > 0 ? openIssues : null,
        compact: compact,
        selected: selected == VallheimDestination.issues,
        onTap: () => onSelect(VallheimDestination.issues),
      ),
      if (profile.showEmployees)
        _DrawerNavTile(
          icon: Icons.group_rounded,
          title: 'Сотрудники',
          subtitle: !compact && employees > 0 ? '$employees в филиале' : null,
          compact: compact,
          selected: selected == VallheimDestination.employees,
          onTap: () => onSelect(VallheimDestination.employees),
        ),
      if (profile.showInventory)
        _DrawerNavTile(
          icon: Icons.warehouse_outlined,
          title: 'Склад',
          subtitle: !compact
              ? (openPickings > 0 ? '$openPickings открытых' : 'Поступления и остатки')
              : null,
          badge: openPickings > 0 ? openPickings : null,
          compact: compact,
          selected: selected == VallheimDestination.inventory,
          onTap: () => onSelect(VallheimDestination.inventory),
        ),
      if (profile.showOrganizers)
        _DrawerNavTile(
          icon: Icons.badge_outlined,
          title: 'Организаторы',
          subtitle: !compact && organizers > 0 ? '$organizers в справочнике' : null,
          compact: compact,
          selected: selected == VallheimDestination.organizers,
          onTap: () => onSelect(VallheimDestination.organizers),
        ),
      if (profile.showSettlements)
        _DrawerNavTile(
          icon: Icons.payments_outlined,
          title: 'Расчёты',
          compact: compact,
          selected: selected == VallheimDestination.settlements,
          onTap: () => onSelect(VallheimDestination.settlements),
        ),
      if (profile.showAdmin)
        _DrawerNavTile(
          icon: Icons.admin_panel_settings_outlined,
          title: 'Админ',
          subtitle: compact ? null : 'Номенклатура и профили',
          compact: compact,
          selected: selected == VallheimDestination.admin,
          onTap: () => onSelect(VallheimDestination.admin),
        ),
    ];

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: headerH,
              child: DrawerHeader(
                margin: EdgeInsets.zero,
                padding: EdgeInsets.fromLTRB(20, dense ? 12 : 20, 20, dense ? 10 : 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [scheme.primary, scheme.primary.withValues(alpha: 0.82)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      AppBranding.name,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: dense ? 20 : null,
                          ),
                    ),
                    if (!dense) ...[
                      const SizedBox(height: 2),
                      Text(
                        profile.personaLabel,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onPrimary.withValues(alpha: 0.86),
                            ),
                      ),
                    ],
                    if (userName.isNotEmpty)
                      Text(
                        userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: scheme.onPrimary.withValues(alpha: 0.75),
                            ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(vertical: compact ? 4 : 8),
                children: navTiles,
              ),
            ),
            const Divider(height: 1),
            _DrawerNavTile(
              icon: Icons.settings_outlined,
              title: 'Настройки',
              subtitle: compact ? null : 'Сервер и выход',
              compact: compact,
              selected: selected == VallheimDestination.settings,
              onTap: () => onSelect(VallheimDestination.settings),
            ),
            SizedBox(height: compact ? 4 : 8),
          ],
        ),
      ),
    );
  }
}

class _DrawerNavTile extends StatelessWidget {
  const _DrawerNavTile({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.badge,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final int? badge;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final vPad = compact ? 0.0 : 3.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: vPad),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer.withValues(alpha: 0.75) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: ListTile(
          dense: compact,
          visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
          minVerticalPadding: compact ? 0 : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: Icon(
            icon,
            size: compact ? 22 : 24,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: compact ? 14.5 : null,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? scheme.primary : scheme.onSurface,
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: badge == null
              ? null
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: selected ? scheme.primary : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badge',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: selected ? scheme.onPrimary : scheme.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
          selected: selected,
          onTap: onTap,
        ),
      ),
    );
  }
}
