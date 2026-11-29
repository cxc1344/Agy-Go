import 'package:material_ui/material_ui.dart';

import '../../theme/endfield_theme.dart';

AgySurfaceTokens agyTokens(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? AgySurfaceTokens.dark : AgySurfaceTokens.light;

class AgyPanel extends StatelessWidget {
  const AgyPanel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color, this.cut = true});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final bool cut;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return Material(
      color: color ?? tokens.surface,
      shape: BeveledRectangleBorder(
        borderRadius: cut
            ? const BorderRadius.only(topRight: Radius.circular(10), bottomLeft: Radius.circular(4))
            : BorderRadius.zero,
        side: BorderSide(color: tokens.border),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class AgySectionHeader extends StatelessWidget {
  const AgySectionHeader(this.label, {super.key, this.index = '//', this.trailing});

  final String label;
  final String index;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          color: const Color(0xFFFFE600),
          child: Text(index, style: const TextStyle(color: Color(0xFF171700), fontSize: 11, fontWeight: FontWeight.w900, fontFamily: 'monospace')),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tokens.ink2, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.15, fontFamily: 'monospace'),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class AgyStatusTag extends StatelessWidget {
  const AgyStatusTag(this.text, {super.key, this.color, this.icon});

  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    final signal = color ?? tokens.ink2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(border: Border.all(color: signal), color: signal.withValues(alpha: .08)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: signal), const SizedBox(width: 5)],
          Text(text.toUpperCase(), style: TextStyle(color: signal, fontSize: 11, fontWeight: FontWeight.w800, fontFamily: 'monospace')),
        ],
      ),
    );
  }
}

class AgyMetric extends StatelessWidget {
  const AgyMetric({super.key, required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: TextStyle(color: tokens.ink2, fontSize: 11, letterSpacing: .9, fontFamily: 'monospace')),
        const SizedBox(height: 5),
        Text(value, style: TextStyle(color: valueColor ?? tokens.ink, fontSize: 18, height: 1.2, fontWeight: FontWeight.w800, fontFamily: 'monospace')),
      ],
    );
  }
}

class BlueprintHeader extends StatelessWidget {
  const BlueprintHeader({super.key, required this.title, required this.subtitle, this.trailing});

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return AgyPanel(
      color: tokens.surface,
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _BlueprintPainter(tokens.ink2.withValues(alpha: .09)))),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AgySectionHeader('Antigravity industrial console', index: 'AGY'),
                      const SizedBox(height: 18),
                      Text(title, style: TextStyle(color: tokens.ink, fontSize: 27, height: 1.05, fontWeight: FontWeight.w900, letterSpacing: -.8)),
                      const SizedBox(height: 8),
                      Text(subtitle, style: TextStyle(color: tokens.ink2, fontSize: 13, height: 1.4)),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BlueprintPainter extends CustomPainter {
  const _BlueprintPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = size.width * .58; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y < size.height; y += 24) {
      canvas.drawLine(Offset(size.width * .58, y), Offset(size.width, y), paint);
    }
    canvas.drawLine(Offset(size.width * .62, size.height * .8), Offset(size.width * .95, size.height * .2), paint);
  }

  @override
  bool shouldRepaint(_BlueprintPainter oldDelegate) => oldDelegate.color != color;
}
