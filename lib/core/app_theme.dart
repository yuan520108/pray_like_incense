import 'package:flutter/material.dart';

const Color appBackground = Color(0xFF2D3656);
const Color appSurface = Color(0xFF414D70);
const Color appDarkSurface = Color(0xFF191A31);
const Color appCard = Color(0xFFFFFEFC);
const Color appCream = Color(0xFFFFF9EC);
const Color appGold = Color(0xFFFFDA82);
const Color appYellow = Color(0xFFFFD000);
const Color appGray = Color(0xFFD8D8D8);
const Color appIconBrown = Color(0xFF76502D);
const Color appCommentBlue = Color(0xFF3498DB);

BoxDecoration appCardDecoration({Color? color}) => BoxDecoration(
  color: color ?? appCard,
  borderRadius: BorderRadius.circular(22),
);

class SoundWaveform extends StatelessWidget {
  final double level;
  final bool isListening;
  final double height;

  const SoundWaveform({
    super.key,
    this.level = 0,
    this.isListening = false,
    this.height = 44,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = isListening
        ? (level.abs().clamp(0, 12) / 12).clamp(0.12, 1.0)
        : 0.0;
    return SizedBox(
      height: height,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(17, (index) {
          final distance = (index - 8).abs();
          final shapeFactor = 1 - (distance / 12);
          final barHeight = isListening
              ? (height * (0.28 + normalized * (0.24 + shapeFactor * 0.48)))
                    .clamp(8.0, height)
              : height * 0.14;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: 4,
            height: barHeight,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isListening ? appGold : const Color(0x80515050),
              borderRadius: BorderRadius.circular(8),
            ),
          );
        }),
      ),
    );
  }
}
