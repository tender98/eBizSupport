import 'package:flutter/material.dart';

const _kVersionGap = 7.0;
const _kVersionFontScale = 0.92;
const _kVersionOpacity = 0.6;

/// The name of the program and, less prominent, its version. For the title bar of a window.
class AppTitle extends StatelessWidget {
  final String name;

  /// Empty while it is not known yet.
  final String version;
  final double fontSize;

  const AppTitle({
    Key? key,
    required this.name,
    required this.version,
    required this.fontSize,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(context).style.color;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(name, maxLines: 1, style: TextStyle(fontSize: fontSize)),
      if (version.isNotEmpty)
        // Gives way first if the window is narrow.
        Flexible(
          child: Padding(
            padding: const EdgeInsets.only(left: _kVersionGap),
            child: Text(
              version,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize * _kVersionFontScale,
                color: color?.withOpacity(_kVersionOpacity),
              ),
            ),
          ),
        ),
    ]);
  }
}
