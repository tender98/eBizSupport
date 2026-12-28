import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/support_controls.dart';
import 'package:flutter_hbb/models/support_model.dart';

const _kWidth = 340.0;
const _kBarHeight = 68.0;
const _kButtonHeight = 36.0;

/// What the person is told about their remote desktop. Closing it stops the
/// support, unless they allow the program to run with more rights.
enum SupportRdpNotice {
  none(0),
  ask(112),
  warning(44);

  final double _height;
  const SupportRdpNotice(this._height);
}

/// The size of [SupportControlled], which fills its window.
Size supportControlledSize(SupportRdpNotice notice) =>
    Size(_kWidth, _kBarHeight + notice._height);

/// Tells the supported person that someone is in control, and lets them end it.
class SupportControlled extends StatelessWidget {
  final Widget icon;
  final int seconds;

  /// The connection was lost, and the agent may come back.
  final bool isReconnecting;

  final SupportRdpNotice notice;
  final String Function(String) translate;
  final VoidCallback onEnd;
  final VoidCallback onAllow;
  final VoidCallback onDecline;

  const SupportControlled({
    Key? key,
    required this.icon,
    required this.seconds,
    this.isReconnecting = false,
    required this.notice,
    required this.translate,
    required this.onEnd,
    required this.onAllow,
    required this.onDecline,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration:
          BoxDecoration(border: Border.all(color: _color, width: 2)),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(children: [
        Expanded(child: _bar()),
        if (notice != SupportRdpNotice.none)
          SizedBox(
            height: notice._height,
            width: double.infinity,
            child: notice == SupportRdpNotice.ask ? _ask() : _warning(),
          ),
      ]),
    );
  }

  Color get _color => isReconnecting ? kSupportSubtle : kSupportBlue;

  Widget _text(String key, {required int maxLines, required Color color}) =>
      Text(translate(key),
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: 12, height: 1.45));

  Widget _warning() =>
      _text('support-guest-rdp-warning', maxLines: 2, color: kSupportRed);

  Widget _ask() => Column(children: [
        Expanded(
          child: Align(
            alignment: Alignment.topLeft,
            child:
                _text('support-guest-rdp-ask', maxLines: 3, color: kSupportInk),
          ),
        ),
        SizedBox(
          height: _kButtonHeight,
          child: Row(children: [
            Expanded(
              child: SupportButton(
                label: translate('support-guest-rdp-decline'),
                isPrimary: false,
                onPressed: onDecline,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SupportButton(
                label: translate('support-guest-rdp-allow'),
                onPressed: onAllow,
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
      ]);

  Widget _bar() => Row(children: [
        icon,
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  translate(isReconnecting
                      ? 'support-guest-reconnecting'
                      : 'support-guest-controlled'),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
              Text(formatSupportDuration(seconds),
                  style: const TextStyle(color: kSupportSubtle, fontSize: 12)),
            ],
          ),
        ),
        SizedBox(
          height: _kButtonHeight,
          child: SupportButton(
            label: translate('support-guest-end'),
            color: kSupportRed,
            onPressed: onEnd,
          ),
        ),
      ]);
}
