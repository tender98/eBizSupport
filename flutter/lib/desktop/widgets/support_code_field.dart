import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/support_model.dart';

const _kGroupSize = 3;

/// Nine boxes for a one-time support code. A single invisible text field takes
/// the input, so pasting and correcting work as usual.
class SupportCodeField extends StatefulWidget {
  final TextEditingController controller;
  final Color color;
  final bool hasError;
  final VoidCallback onSubmitted;

  const SupportCodeField({
    Key? key,
    required this.controller,
    required this.color,
    required this.onSubmitted,
    this.hasError = false,
  }) : super(key: key);

  @override
  State<SupportCodeField> createState() => _SupportCodeFieldState();
}

class _SupportCodeFieldState extends State<SupportCodeField> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: Stack(children: [
        AnimatedBuilder(
          animation: Listenable.merge([widget.controller, _focusNode]),
          builder: (context, _) => _boxes(widget.controller.text),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              autofocus: true,
              showCursor: false,
              enableInteractiveSelection: false,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(kSupportCodeLength),
              ],
              onSubmitted: (_) {
                widget.onSubmitted();
                _focusNode.requestFocus();
              },
            ),
          ),
        ),
      ]),
    );
  }

  Widget _boxes(String text) {
    final children = <Widget>[];
    for (var i = 0; i < kSupportCodeLength; i++) {
      if (i > 0) children.add(SizedBox(width: i % _kGroupSize == 0 ? 17 : 5));
      children.add(Expanded(child: _box(text, i)));
    }
    return Row(children: children);
  }

  Widget _box(String text, int index) {
    final isNext = _focusNode.hasFocus && index == text.length;
    final borderColor = isNext
        ? widget.color
        : widget.hasError
            ? Colors.red.shade700
            : const Color(0xFFCFD6DD);
    return Container(
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: isNext ? 2 : 1.5),
      ),
      child: Text(
        index < text.length ? text[index] : '',
        style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1D2733)),
      ),
    );
  }
}
