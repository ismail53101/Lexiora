import 'package:flutter/material.dart';

/// Original DarsNexa document-type mark. Intentionally avoids Microsoft Word
/// and Adobe Acrobat brand marks while keeping PDF and Word easy to distinguish.
class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({
    super.key,
    required this.isWord,
    this.size = 24,
  });

  final bool isWord;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size * 1.12),
      painter: _FileTypeIconPainter(isWord: isWord),
    );
  }
}

class _FileTypeIconPainter extends CustomPainter {
  const _FileTypeIconPainter({required this.isWord});

  final bool isWord;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = size.width / 48;
    canvas.save();
    canvas.scale(scale, scale);

    final Color accent = isWord
        ? const Color(0xFF1677E8)
        : const Color(0xFFE53935);
    final Paint fill = Paint()..color = accent;
    final Paint stroke = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeJoin = StrokeJoin.round;

    final Path page = Path()
      ..moveTo(8, 3)
      ..lineTo(30, 3)
      ..lineTo(42, 15)
      ..lineTo(42, 51)
      ..quadraticBezierTo(42, 54, 39, 54)
      ..lineTo(8, 54)
      ..quadraticBezierTo(5, 54, 5, 51)
      ..lineTo(5, 6)
      ..quadraticBezierTo(5, 3, 8, 3)
      ..close();

    if (isWord) {
      canvas.drawPath(page, Paint()..color = const Color(0xFFEAF4FF));
      canvas.drawPath(page, stroke);
      final Path fold = Path()
        ..moveTo(30, 3)
        ..lineTo(30, 14)
        ..lineTo(42, 14);
      canvas.drawPath(fold, stroke);
      final Paint line = Paint()
        ..color = accent
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round;
      for (final double y in [23, 31, 39]) {
        canvas.drawLine(13 == 0 ? Offset.zero : Offset(13, y), Offset(34, y), line);
      }
      final TextPainter doc = TextPainter(
        text: const TextSpan(
          text: 'DOC',
          style: TextStyle(
            color: Color(0xFF125FC1),
            fontSize: 8.5,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      doc.paint(canvas, Offset(14, 42));
    } else {
      canvas.drawPath(page, fill);
      final Path fold = Path()
        ..moveTo(30, 3)
        ..lineTo(30, 15)
        ..lineTo(42, 15);
      canvas.drawPath(fold, Paint()
        ..color = const Color(0xFFFF8A80)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round);
      final TextPainter pdf = TextPainter(
        text: const TextSpan(
          text: 'PDF',
          style: TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      pdf.paint(canvas, Offset((48 - pdf.width) / 2, 31));
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FileTypeIconPainter oldDelegate) =>
      oldDelegate.isWord != isWord;
}
