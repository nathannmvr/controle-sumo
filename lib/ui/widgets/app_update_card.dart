import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_updater.dart';

class AppUpdateCard extends StatefulWidget {
  const AppUpdateCard({super.key});

  @override
  State<AppUpdateCard> createState() => _AppUpdateCardState();
}

class _AppUpdateCardState extends State<AppUpdateCard> {
  late final AppUpdater _updater = AppUpdater();

  @override
  void dispose() {
    _updater.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: _updater,
      builder: (context, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.system_update_alt),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Atualização do app',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                        SizedBox(height: 3),
                        Text('Verifica a última Release publicada no GitHub.'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _updater.isBusy ? null : _updater.checkForUpdates,
                    child: Text(_updater.isBusy
                        ? (_updater.isDownloading ? 'Baixando' : 'Verificando')
                        : 'Verificar'),
                  ),
                ],
              ),
              if (_updater.isBusy) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _updater.downloadProgress),
              ],
              if (_updater.message case final message?) ...[
                const SizedBox(height: 8),
                Text(
                  message,
                  style: TextStyle(
                    color: _updater.isError ? Theme.of(context).colorScheme.error : null,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
