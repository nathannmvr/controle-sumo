import 'package:flutter/widgets.dart';

import '../data/app_settings.dart';
import '../data/session_store.dart';
import '../state/config_controller.dart';
import '../state/manual_drive_controller.dart';
import '../state/robot_controller.dart';
import '../state/session_recorder.dart';

/// Disponibiliza os controladores para a árvore de widgets.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.robot,
    required this.config,
    required this.manual,
    required this.recorder,
    required this.settings,
    required this.store,
    required super.child,
  });

  final RobotController robot;
  final ConfigController config;
  final ManualDriveController manual;
  final SessionRecorder recorder;
  final AppSettings settings;
  final SessionStore store;

  static AppScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope não encontrado na árvore.');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => false;
}
