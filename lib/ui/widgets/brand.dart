import 'package:flutter/material.dart';

import '../theme.dart';

const String vulkarisLogoAsset = 'assets/images/vulkaris_logo.png';

/// Logo circular da Vulkaris Robotics Team.
class VulkarisLogo extends StatelessWidget {
  const VulkarisLogo({super.key, this.size = 40, this.glow = false});

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      vulkarisLogoAsset,
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Logo Vulkaris Robotics Team',
    );
    if (!glow) return image;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: VulkarisColors.primary.withValues(alpha: 0.30),
            blurRadius: size * 0.35,
            spreadRadius: size * 0.02,
          ),
          BoxShadow(
            color: VulkarisColors.accent.withValues(alpha: 0.18),
            blurRadius: size * 0.6,
          ),
        ],
      ),
      child: image,
    );
  }
}

/// "VULKARIS" em Orbitron com o gradiente branco → azul do site.
class VulkarisWordmark extends StatelessWidget {
  const VulkarisWordmark({super.key, this.fontSize = 34, this.subtitle = 'ROBOTICS TEAM'});

  final double fontSize;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gradient = dark
        ? VulkarisColors.titleGradient
        : const LinearGradient(
            colors: [VulkarisColors.lightText, VulkarisColors.lightPrimary]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => gradient.createShader(bounds),
          child: Text(
            'VULKARIS',
            style: TextStyle(
              fontFamily: VulkarisFonts.display,
              fontWeight: FontWeight.w900,
              fontSize: fontSize,
              letterSpacing: fontSize * 0.08,
              height: 1.05,
            ),
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            style: TextStyle(
              fontFamily: VulkarisFonts.display,
              fontWeight: FontWeight.w500,
              fontSize: fontSize * 0.34,
              letterSpacing: fontSize * 0.14,
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// Cabeçalho de destaque com logo, nome da equipe e nome do app.
class VulkarisHero extends StatelessWidget {
  const VulkarisHero({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant, width: 1.5),
        gradient: RadialGradient(
          center: const Alignment(0.8, -0.2),
          radius: 1.3,
          colors: [
            scheme.primary.withValues(alpha: 0.16),
            scheme.secondary.withValues(alpha: 0.06),
            scheme.surfaceContainer,
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: VulkarisWordmark(fontSize: 30),
                ),
                const SizedBox(height: 10),
                Text(
                  'Controle Sumô',
                  style: TextStyle(
                    fontFamily: VulkarisFonts.display,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    letterSpacing: 1,
                    color: scheme.secondary,
                  ),
                ),
                Text(
                  'Controle e telemetria BLE do robô de sumô',
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const VulkarisLogo(size: 96, glow: true),
        ],
      ),
    );
  }
}
