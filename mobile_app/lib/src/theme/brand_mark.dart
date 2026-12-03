import 'package:flutter/material.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({
    this.size = 72,
    this.showWordmark = false,
    this.wordmarkColor = const Color(0xFF132018),
    super.key,
  });

  final double size;
  final bool showWordmark;
  final Color wordmarkColor;

  @override
  Widget build(BuildContext context) {
    final mark = SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: size * 0.05,
            top: size * 0.02,
            child: Text(
              'D',
              style: TextStyle(
                color: const Color(0xFFF57C00),
                fontSize: size * 0.92,
                fontWeight: FontWeight.w900,
                height: 0.95,
              ),
            ),
          ),
          Positioned(
            left: size * 0.22,
            top: size * 0.18,
            child: Text(
              'S',
              style: TextStyle(
                color: const Color(0xFF2E7D32),
                fontSize: size * 0.82,
                fontWeight: FontWeight.w900,
                height: 0.9,
              ),
            ),
          ),
        ],
      ),
    );

    if (!showWordmark) {
      return mark;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        SizedBox(width: size * 0.16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Daily',
              style: TextStyle(
                color: wordmarkColor,
                fontSize: size * 0.38,
                fontWeight: FontWeight.w800,
                height: 0.95,
              ),
            ),
            Text(
              'Shop',
              style: TextStyle(
                color: const Color(0xFFF57C00),
                fontSize: size * 0.4,
                fontWeight: FontWeight.w900,
                height: 0.95,
              ),
            ),
            Text(
              'Smart Shopping Made Easy',
              style: TextStyle(
                color: wordmarkColor.withAlpha(160),
                fontSize: size * 0.16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
