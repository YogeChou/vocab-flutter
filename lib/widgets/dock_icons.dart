import 'package:flutter/cupertino.dart';

/// Glyphs that have no CupertinoIcons counterpart for the Vocab SF Symbols.
abstract final class DockIcons {
  /// SF Symbol `books.vertical` / `books.vertical.fill`.
  static Widget booksVertical({required Color color, double size = 24}) =>
      SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _BooksVerticalPainter(color)),
      );
}

/// Three upright books — matches SF Symbol `books.vertical.fill`.
class _BooksVerticalPainter extends CustomPainter {
  _BooksVerticalPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final w = size.width * 0.18;
    final gap = size.width * 0.08;
    final left = size.width * 0.14;
    final top = size.height * 0.12;
    final h = size.height * 0.76;
    final radius = Radius.circular(size.width * 0.05);

    canvas.save();
    canvas.translate(left + w * 0.5, top + h * 0.5);
    canvas.rotate(-0.08);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w, height: h),
        radius,
      ),
      paint,
    );
    canvas.restore();

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          left + w + gap,
          top - size.height * 0.02,
          w,
          h + size.height * 0.04,
        ),
        radius,
      ),
      paint,
    );

    canvas.save();
    canvas.translate(left + 2 * (w + gap) + w * 0.5, top + h * 0.5);
    canvas.rotate(0.1);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w, height: h * 0.96),
        radius,
      ),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BooksVerticalPainter oldDelegate) =>
      oldDelegate.color != color;
}
