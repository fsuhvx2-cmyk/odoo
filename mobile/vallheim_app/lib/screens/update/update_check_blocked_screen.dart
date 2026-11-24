import 'package:flutter/material.dart';

class UpdateCheckBlockedScreen extends StatelessWidget {
  const UpdateCheckBlockedScreen({
    super.key,
    required this.message,
    required this.onRetry,
    this.onOpenConnectionSettings,
  });

  final String message;
  final Future<void> Function() onRetry;
  final VoidCallback? onOpenConnectionSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Icon(Icons.cloud_off_rounded, size: 64, color: scheme.error),
              const SizedBox(height: 20),
              Text(
                'Не удалось проверить обновление',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Проверить снова'),
              ),
              if (onOpenConnectionSettings != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: onOpenConnectionSettings,
                  child: const Text('Настройки подключения'),
                ),
              ],
              const Spacer(),
              Text(
                'Вход заблокирован до подтверждения допустимой версии клиента.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
