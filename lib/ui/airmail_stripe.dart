import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A thin, static air-mail border: short diagonal red and blue dashes on the
/// paper colour. Shown along the top edge of the compose sheet only.
class AirmailStripe extends StatelessWidget {
  const AirmailStripe({super.key, this.height = 3});
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = MailColors.of(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: AirmailStripePainter(
          red: colors.stripeRed,
          blue: colors.stripeBlue,
        ),
      ),
    );
  }
}

class AirmailStripePainter extends CustomPainter {
  const AirmailStripePainter({
    required this.red,
    required this.blue,
    this.dash = 14,
    this.space = 6,
  });

  final Color red, blue;
  final double dash, space;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final paints = [Paint()..color = red, Paint()..color = blue];
    var x = -h;
    var i = 0;
    while (x < size.width) {
      canvas.drawPath(
        Path()
          ..moveTo(x, h)
          ..lineTo(x + dash, h)
          ..lineTo(x + dash + h, 0)
          ..lineTo(x + h, 0)
          ..close(),
        paints[i % 2],
      );
      x += dash + space;
      i++;
    }
  }

  @override
  bool shouldRepaint(AirmailStripePainter old) =>
      old.red != red || old.blue != blue;
}
