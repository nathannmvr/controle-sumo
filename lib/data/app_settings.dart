import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferências locais do operador.
class AppSettings extends ChangeNotifier {
  static const _kGood = 'rssi_good';
  static const _kWeak = 'rssi_weak';
  static const _kAutoRecord = 'auto_record';

  SharedPreferences? _prefs;

  /// RSSI (dBm) a partir do qual o sinal é exibido como bom.
  int rssiGood = -65;

  /// Abaixo deste RSSI (dBm) o sinal é exibido como fraco.
  int rssiWeak = -80;

  /// Gravar automaticamente cada partida (do START até STOP/FAULT).
  bool autoRecord = true;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    rssiGood = prefs.getInt(_kGood) ?? rssiGood;
    rssiWeak = prefs.getInt(_kWeak) ?? rssiWeak;
    autoRecord = prefs.getBool(_kAutoRecord) ?? autoRecord;
    if (rssiWeak >= rssiGood) rssiWeak = rssiGood - 5;
  }

  Future<void> update({int? good, int? weak, bool? autoRecord}) async {
    if (good != null) rssiGood = good;
    if (weak != null) rssiWeak = weak;
    if (rssiWeak >= rssiGood) rssiWeak = rssiGood - 5;
    if (autoRecord != null) this.autoRecord = autoRecord;
    notifyListeners();
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setInt(_kGood, rssiGood);
    await prefs.setInt(_kWeak, rssiWeak);
    await prefs.setBool(_kAutoRecord, this.autoRecord);
  }
}
