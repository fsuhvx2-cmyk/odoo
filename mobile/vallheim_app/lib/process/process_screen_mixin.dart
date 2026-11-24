import 'package:flutter/material.dart';

import '../api/odoo_client.dart';

/// Шаблон экрана процесса: загрузка, ошибка, refresh, RPC с snackbar.
mixin ProcessScreenMixin<T extends StatefulWidget> on State<T> {
  bool processLoading = false;
  String? processError;

  Future<void> runProcess(
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    try {
      await action();
      if (successMessage != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(successMessage)),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  Future<R?> runProcessResult<R>(Future<R> Function() action) async {
    try {
      return await action();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
      return null;
    }
  }

  Widget processBody({
    required bool loading,
    required String? error,
    required Widget Function(BuildContext) builder,
    Future<void> Function()? onRefresh,
  }) {
    if (loading && error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return Center(child: Text(error!));
    }
    final content = builder(context);
    if (onRefresh == null) return content;
    return RefreshIndicator(onRefresh: onRefresh, child: content);
  }
}
