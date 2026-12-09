enum ConfigType { flag, integer, decimal }

enum ConfigGroup {
  safety('Segurança'),
  motors('Motores'),
  speeds('Velocidades'),
  target('Alvo'),
  sharp('Calibração Sharp'),
  edgeManeuver('Manobra de borda');

  const ConfigGroup(this.label);
  final String label;
}

/// Parâmetro remoto do firmware (seção 1.5 da especificação).
class ConfigKeySpec {
  const ConfigKeySpec({
    required this.key,
    required this.label,
    required this.group,
    required this.type,
    required this.min,
    required this.max,
    required this.defaultValue,
    this.unit = '',
    this.help = '',
  });

  final String key;
  final String label;
  final ConfigGroup group;
  final ConfigType type;
  final num min;
  final num max;
  final String defaultValue;
  final String unit;
  final String help;

  String get rangeText =>
      '${formatConfigNumber(min)} a ${formatConfigNumber(max)}${unit.isEmpty ? '' : ' $unit'}';

  num? parse(String input) {
    final text = input.trim().replaceAll(',', '.');
    final num? value = switch (type) {
      ConfigType.decimal => double.tryParse(text),
      ConfigType.integer || ConfigType.flag => int.tryParse(text),
    };
    if (value is double && !value.isFinite) return null;
    return value;
  }

  /// Retorna a mensagem de erro, ou `null` se o valor estiver dentro do limite.
  String? validate(String input) {
    if (input.trim().isEmpty) return 'Informe um valor.';
    final value = parse(input);
    if (value == null) {
      return type == ConfigType.decimal
          ? 'Número inválido.'
          : 'Use um número inteiro.';
    }
    if (value < min || value > max) return 'Fora do limite ($rangeText).';
    return null;
  }

  /// Texto enviado em `SET,<CHAVE>,<VALOR>`.
  String normalize(String input) {
    final value = parse(input);
    if (value == null) throw FormatException('Valor inválido: $input');
    return type == ConfigType.decimal
        ? value.toDouble().toString()
        : value.toInt().toString();
  }
}

String formatConfigNumber(num v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

const List<ConfigKeySpec> configKeys = [
  ConfigKeySpec(
    key: 'TEST',
    label: 'Modo de teste (motores bloqueados)',
    help: '1 bloqueia os motores e START é recusado. 0 apenas habilita os motores.',
    group: ConfigGroup.safety,
    type: ConfigType.flag,
    min: 0,
    max: 1,
    defaultValue: '1',
  ),
  ConfigKeySpec(
    key: 'BLEFS',
    label: 'Parar quando o BLE desconectar',
    help: '0 permite que o modo autônomo continue após perder o link.',
    group: ConfigGroup.safety,
    type: ConfigType.flag,
    min: 0,
    max: 1,
    defaultValue: '1',
  ),
  ConfigKeySpec(
    key: 'EDGE',
    label: 'Borda = nível lógico ALTO',
    help: '1 (HIGH) ou 0 (LOW) indica linha branca nos TCRT5000.',
    group: ConfigGroup.safety,
    type: ConfigType.flag,
    min: 0,
    max: 1,
    defaultValue: '1',
  ),
  ConfigKeySpec(
    key: 'INVESQ',
    label: 'Inverter motor esquerdo',
    help: '1 inverte o sentido do motor esquerdo; 0 usa o sentido normal.',
    group: ConfigGroup.motors,
    type: ConfigType.flag,
    min: 0,
    max: 1,
    defaultValue: '0',
  ),
  ConfigKeySpec(
    key: 'INVDIR',
    label: 'Inverter motor direito',
    help: '1 inverte o sentido do motor direito; 0 usa o sentido normal.',
    group: ConfigGroup.motors,
    type: ConfigType.flag,
    min: 0,
    max: 1,
    defaultValue: '1',
  ),
  ConfigKeySpec(
    key: 'SEARCH',
    label: 'Velocidade de busca',
    group: ConfigGroup.speeds,
    type: ConfigType.integer,
    min: 0,
    max: 100,
    defaultValue: '26',
    unit: '%',
  ),
  ConfigKeySpec(
    key: 'ALIGN',
    label: 'Velocidade de alinhamento',
    group: ConfigGroup.speeds,
    type: ConfigType.integer,
    min: 0,
    max: 100,
    defaultValue: '29',
    unit: '%',
  ),
  ConfigKeySpec(
    key: 'ATTACK',
    label: 'Velocidade de ataque',
    group: ConfigGroup.speeds,
    type: ConfigType.integer,
    min: 0,
    max: 100,
    defaultValue: '50',
    unit: '%',
  ),
  ConfigKeySpec(
    key: 'AGG',
    label: 'Ataque agressivo (S3)',
    group: ConfigGroup.speeds,
    type: ConfigType.integer,
    min: 0,
    max: 100,
    defaultValue: '70',
    unit: '%',
  ),
  ConfigKeySpec(
    key: 'ESCAPE',
    label: 'Velocidade de fuga',
    group: ConfigGroup.speeds,
    type: ConfigType.integer,
    min: 0,
    max: 100,
    defaultValue: '35',
    unit: '%',
  ),
  ConfigKeySpec(
    key: 'MANUAL',
    label: 'Limite do controle manual',
    group: ConfigGroup.speeds,
    type: ConfigType.integer,
    min: 10,
    max: 100,
    defaultValue: '100',
    unit: '%',
  ),
  ConfigKeySpec(
    key: 'RANGE',
    label: 'Alcance máximo do alvo',
    group: ConfigGroup.target,
    type: ConfigType.decimal,
    min: 20,
    max: 150,
    defaultValue: '95.0',
    unit: 'cm',
  ),
  ConfigKeySpec(
    key: 'MEMORY',
    label: 'Persistência após perder o alvo',
    group: ConfigGroup.target,
    type: ConfigType.integer,
    min: 0,
    max: 999999999,
    defaultValue: '270',
    unit: 'ms',
    help: 'Digite 0 para Ilimitado; de 1 a 999.999.999 ms para definir a duração.',
  ),
  ConfigKeySpec(
    key: 'SHK',
    label: 'Coeficiente Sharp',
    group: ConfigGroup.sharp,
    type: ConfigType.decimal,
    min: 100,
    max: 50000,
    defaultValue: '10650.08',
  ),
  ConfigKeySpec(
    key: 'SHP',
    label: 'Expoente Sharp',
    group: ConfigGroup.sharp,
    type: ConfigType.decimal,
    min: -1.5,
    max: -0.1,
    defaultValue: '-0.935',
  ),
  ConfigKeySpec(
    key: 'SHO',
    label: 'Offset Sharp',
    group: ConfigGroup.sharp,
    type: ConfigType.decimal,
    min: -50,
    max: 50,
    defaultValue: '-10.0',
    unit: 'cm',
  ),
  ConfigKeySpec(
    key: 'RMIN',
    label: 'Recuo mínimo da borda',
    help: 'Deve ser ≤ RMAX.',
    group: ConfigGroup.edgeManeuver,
    type: ConfigType.integer,
    min: 50,
    max: 1000,
    defaultValue: '180',
    unit: 'ms',
  ),
  ConfigKeySpec(
    key: 'RMAX',
    label: 'Recuo máximo da borda',
    help: 'Deve ser ≥ RMIN.',
    group: ConfigGroup.edgeManeuver,
    type: ConfigType.integer,
    min: 50,
    max: 8000,
    defaultValue: '600',
    unit: 'ms',
  ),
  ConfigKeySpec(
    key: 'TURN',
    label: 'Duração do giro de fuga',
    group: ConfigGroup.edgeManeuver,
    type: ConfigType.integer,
    min: 50,
    max: 3000,
    defaultValue: '230',
    unit: 'ms',
  ),
];

ConfigKeySpec? configSpecFor(String key) {
  for (final s in configKeys) {
    if (s.key == key) return s;
  }
  return null;
}
