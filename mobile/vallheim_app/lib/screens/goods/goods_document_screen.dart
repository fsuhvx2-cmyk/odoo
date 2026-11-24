import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/app_profile.dart';
import 'goods_document_admin_screen.dart';
import 'goods_document_employee_screen.dart';

/// Единый документ «отпуск + приёмка» — маршрут по роли.
class GoodsDocumentScreen {
  static Route<void> route({
    required VallheimApi api,
    required int issueId,
    required AppProfile profile,
    String? preferPhase,
  }) {
    return MaterialPageRoute<void>(
      builder: (_) => profile.isStaff
          ? GoodsDocumentEmployeeScreen(
              api: api,
              issueId: issueId,
              preferPhase: preferPhase,
            )
          : GoodsDocumentAdminScreen(api: api, issueId: issueId),
    );
  }

  static Future<void> open(
    BuildContext context, {
    required VallheimApi api,
    required int issueId,
    required AppProfile profile,
    String? preferPhase,
  }) {
    return Navigator.push(
      context,
      route(
        api: api,
        issueId: issueId,
        profile: profile,
        preferPhase: preferPhase,
      ),
    );
  }
}
