import 'package:flutter/material.dart';

const kSupportBlue = Color(0xFF0066B3);
const kSupportInk = Color(0xFF1D2733);
const kSupportSubtle = Color(0xFF5D6875);
const kSupportLine = Color(0xFFCFD6DD);
const kSupportRed = Color(0xFFC8322B);

const kSupportSmallText = TextStyle(color: kSupportSubtle, fontSize: 12);

class SupportTitle extends StatelessWidget {
  final String text;
  const SupportTitle(this.text, {Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700));
}

class SupportButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isPrimary;
  final Color color;

  const SupportButton({
    Key? key,
    required this.label,
    required this.onPressed,
    this.isPrimary = true,
    this.color = kSupportBlue,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: isPrimary ? Colors.white : kSupportInk,
        backgroundColor: isPrimary ? color : Colors.white,
        disabledForegroundColor: kSupportSubtle,
        disabledBackgroundColor: const Color(0xFFDDE3E8),
        minimumSize: color == kSupportRed ? null : const Size.fromHeight(44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: isPrimary
              ? BorderSide.none
              : const BorderSide(color: kSupportLine),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}
