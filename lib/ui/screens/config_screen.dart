import 'package:flutter/material.dart';

import '../../core/config_keys.dart';
import '../../state/config_controller.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Tela 4: configuração remota dos parâmetros do firmware.
class ConfigScreen extends StatelessWidget {
  const ConfigScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final config = scope.config;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.robot, config]),
      builder: (context, _) {
        final lock = config.lockReason;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (lock != null)
              Card(
                color: SumoColors.warning,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    const Icon(Icons.lock, color: Colors.black),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(lock,
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
              ),
            if (config.loading) ...[
              LinearProgressIndicator(value: config.loadedCount / config.totalKeys),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('Lendo configuração ${config.loadedCount}/${config.totalKeys}…'),
              ),
            ],
            const Text(
              'Valores exibidos são os confirmados pelo firmware. Ajustes são salvos na NVS do '
              'robô e só são aceitos com o robô em STOP e sem falha.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: scope.robot.isReady && !config.loading ? config.loadAll : null,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Recarregar'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: config.canEdit ? () => _reset(context, config) : null,
                  icon: const Icon(Icons.restore),
                  label: const Text('Padrões'),
                ),
              ),
            ]),
            for (final group in ConfigGroup.values) ...[
              SectionTitle(group.label),
              Card(
                child: Column(children: [
                  for (final spec in configKeys.where((k) => k.group == group))
                    _ConfigTile(spec: spec, config: config),
                ]),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _reset(BuildContext context, ConfigController config) async {
    final ok = await confirmDialog(
      context,
      title: 'Restaurar padrões?',
      message: 'Envia RESETCFG: todos os parâmetros voltam ao padrão do firmware '
          '(inclusive TEST=1 e BLEFS=1) e o robô volta para AUTO/S1.',
      confirmLabel: 'Restaurar',
    );
    if (!ok || !context.mounted) return;
    final o = await config.reset();
    if (context.mounted) showOutcome(context, o);
  }
}

class _ConfigTile extends StatelessWidget {
  const _ConfigTile({required this.spec, required this.config});

  final ConfigKeySpec spec;
  final ConfigController config;

  @override
  Widget build(BuildContext context) {
    final value = config.value(spec.key);
    final error = config.loadError(spec.key);
    final busy = config.busyKey == spec.key;
    final displayedValue = value == null
        ? '—'
        : spec.key == 'MEMORY' && value == '0'
            ? 'Ilimitado'
            : '$value${spec.unit.isEmpty ? '' : ' ${spec.unit}'}';
    final subtitle = [
      spec.key,
      if (spec.help.isNotEmpty) spec.help,
      'Limite: ${spec.rangeText} • padrão ${spec.defaultValue}',
      if (error != null && value == null) 'Erro na leitura: $error',
    ].join('\n');

    if (spec.type == ConfigType.flag) {
      return SwitchListTile(
        title: Text(spec.label, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(subtitle),
        isThreeLine: true,
        secondary: busy
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
            : Text(value ?? '—', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        value: value == '1',
        onChanged: value == null || !config.canEdit ? null : (v) => _toggle(context, v),
      );
    }

    return ListTile(
      title: Text(spec.label, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle),
      isThreeLine: true,
      trailing: busy
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayedValue,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                if (config.canEdit && value != null) const Icon(Icons.edit, size: 20),
              ],
            ),
      onTap: config.canEdit && value != null ? () => _edit(context, value) : null,
    );
  }

  Future<void> _toggle(BuildContext context, bool on) async {
    if (spec.key == 'TEST' && !on) {
      final ok = await confirmDialog(
        context,
        title: 'Desativar o modo TEST?',
        message: 'Com TEST=0 os motores poderão se mover após START. '
            'Isto não inicia o robô, mas mantenha-o em local seguro, '
            'com as rodas livres ou dentro do dojo.',
        confirmLabel: 'Habilitar motores',
        danger: true,
      );
      if (!ok || !context.mounted) return;
    }
    if (spec.key == 'BLEFS' && !on) {
      final ok = await confirmDialog(
        context,
        title: 'Desativar parada por desconexão?',
        message: 'Com BLEFS=0 o robô AUTÔNOMO continuará operando se o link BLE cair, '
            'e o botão PARAR do app deixará de alcançá-lo. No modo manual o dead-man '
            'de 350 ms continua ativo.',
        confirmLabel: 'Desativar BLEFS',
        danger: true,
      );
      if (!ok || !context.mounted) return;
    }
    final o = await config.save(spec, on ? '1' : '0');
    if (context.mounted) showOutcome(context, o);
  }

  Future<void> _edit(BuildContext context, String current) async {
    final input = await showDialog<String>(
      context: context,
      builder: (_) => _EditValueDialog(spec: spec, initial: current),
    );
    if (input == null || !context.mounted) return;
    final o = await config.save(spec, input);
    if (context.mounted) showOutcome(context, o);
  }
}

class _EditValueDialog extends StatefulWidget {
  const _EditValueDialog({required this.spec, required this.initial});

  final ConfigKeySpec spec;
  final String initial;

  @override
  State<_EditValueDialog> createState() => _EditValueDialogState();
}

class _EditValueDialogState extends State<_EditValueDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final error = widget.spec.validate(_controller.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    return AlertDialog(
      title: Text('${spec.label} (${spec.key})'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.numberWithOptions(
              signed: spec.min < 0,
              decimal: spec.type == ConfigType.decimal,
            ),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              suffixText: spec.unit,
              errorText: _error,
              helperText: 'Limite: ${spec.rangeText} • padrão ${spec.defaultValue}',
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          if (spec.help.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(spec.help),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(onPressed: _submit, child: const Text('Salvar')),
      ],
    );
  }
}
