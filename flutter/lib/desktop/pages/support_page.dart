import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/app_title.dart';
import 'package:flutter_hbb/desktop/widgets/support_about.dart';
import 'package:flutter_hbb/desktop/widgets/support_code_field.dart';
import 'package:flutter_hbb/desktop/widgets/support_controlled.dart';
import 'package:flutter_hbb/desktop/widgets/support_controls.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/support_model.dart';
import 'package:window_manager/window_manager.dart';

const kSupportWindowSize = Size(380, 416);
const _kControlledWindowMargin = 16.0;
const _kCloseDelay = Duration(seconds: 10);

/// Time to tell the agent before the program ends.
const _kFarewellDelay = Duration(milliseconds: 500);

/// Ends the support first if it is running, then the program.
Future<void> closeSupport() async {
  bind.supportGuestClose();
  await windowManager.hide();
  await Future.delayed(_kFarewellDelay);
  exit(0);
}

/// What is shown while there is no connection.
enum _IdleView { code, about, license }

/// The only page of eBizSupport: takes the code, then shows who is in control.
class SupportPage extends StatefulWidget {
  const SupportPage({Key? key}) : super(key: key);

  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> with WindowListener {
  final _codeController = TextEditingController();
  late final _poller = SupportPoller(
    read: () => bind.supportGuestState(),
    onChanged: (json) => _update(SupportGuestState.fromJson(json)),
  );
  var _state = const SupportGuestState();

  /// The person wants no elevation during this support.
  var _isElevationDeclined = false;
  Timer? _closeTimer;
  var _view = _IdleView.code;
  var _version = '';

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _codeController.addListener(() => setState(() {}));
    _poller.start();
    bind.mainGetVersion().then((version) {
      if (mounted) setState(() => _version = version);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _closeTimer?.cancel();
    _poller.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  void onWindowClose() => closeSupport();

  void _update(SupportGuestState next) {
    if (!mounted) return;
    final previous = _state.status;
    final previousNotice = _rdpNotice;
    setState(() {
      _state = next;
      // A lost connection does not take the answer back.
      if (!next.status.isSupported) _isElevationDeclined = false;
    });
    if (next.status.isSupported) {
      if (!previous.isSupported || _rdpNotice != previousNotice) {
        _showControlledWindow();
      }
    } else if (previous.isSupported) {
      _showNormalWindow();
    }
    if (next.status == previous) return;
    if (next.status == SupportGuestStatus.ended) {
      _closeTimer = Timer(_kCloseDelay, closeSupport);
    }
    if (next.error != null) _codeController.clear();
  }

  SupportRdpNotice get _rdpNotice {
    if (!_state.endsWithRemoteDesktop) return SupportRdpNotice.none;
    return _isElevationDeclined
        ? SupportRdpNotice.warning
        : SupportRdpNotice.ask;
  }

  /// Windows asks for permission then. The notice stays until it is given.
  void _allowElevation() {
    final id = _state.connectionId;
    if (id != null) bind.cmElevatePortable(connId: id);
  }

  void _declineElevation() {
    setState(() => _isElevationDeclined = true);
    _showControlledWindow();
  }

  Future<void> _showControlledWindow() async {
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setSize(supportControlledSize(_rdpNotice));
    await windowManager.setAlignment(Alignment.bottomRight);
    final corner = await windowManager.getPosition();
    await windowManager.setPosition(corner -
        const Offset(_kControlledWindowMargin, _kControlledWindowMargin));
  }

  Future<void> _showNormalWindow() async {
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setSize(kSupportWindowSize);
    await windowManager.center();
    await windowManager.show();
  }

  void _connect() {
    if (_codeController.text.length != kSupportCodeLength) return;
    bind.supportGuestConnect(code: _codeController.text);
    _poller.poll();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: DefaultTextStyle(
        style: const TextStyle(color: kSupportInk, fontSize: 14, height: 1.45),
        child: _state.status.isSupported
            ? _controlled()
            : Container(
                decoration:
                    BoxDecoration(border: Border.all(color: kSupportLine)),
                child: Column(children: [
                  _TitleBar(version: _version),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(27, 20, 27, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Image.asset('assets/logo.png',
                              height: 44, filterQuality: FilterQuality.medium),
                          Expanded(child: _body()),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
      ),
    );
  }

  Widget _body() {
    switch (_state.status) {
      case SupportGuestStatus.connecting:
        return _connecting();
      case SupportGuestStatus.ended:
        return _ended();
      default:
        return _idle();
    }
  }

  void _show(_IdleView view) => setState(() => _view = view);

  Widget _idle() {
    switch (_view) {
      case _IdleView.code:
        return _enterCode();
      case _IdleView.about:
        return SupportAbout(
          appName: bind.mainGetAppNameSync(),
          version: _version,
          translate: translate,
          onLicense: () => _show(_IdleView.license),
          onBack: () => _show(_IdleView.code),
        );
      case _IdleView.license:
        return SupportLicense(
          translate: translate,
          onBack: () => _show(_IdleView.about),
        );
    }
  }

  Widget _enterCode() {
    final error = _state.error;
    final hasError = error != null && _codeController.text.isEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 16),
      SupportTitle(translate('support-guest-title')),
      _Subtitle(translate('support-guest-tip')),
      const SizedBox(height: 14),
      SupportCodeField(
        controller: _codeController,
        color: kSupportBlue,
        hasError: hasError,
        onSubmitted: _connect,
      ),
      if (hasError)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(translate('support-guest-${error.replaceAll('_', '-')}'),
              style: const TextStyle(color: kSupportRed, fontSize: 13)),
        ),
      const SizedBox(height: 14),
      SupportButton(
        label: translate('support-guest-connect'),
        onPressed:
            _codeController.text.length == kSupportCodeLength ? _connect : null,
      ),
      const SizedBox(height: 10),
      Text(translate('support-guest-warning'), style: kSupportSmallText),
      const Spacer(),
      Align(
        alignment: Alignment.centerRight,
        child: InkWell(
          onTap: () => _show(_IdleView.about),
          child: Text(translate('support-about'),
              style: const TextStyle(
                  color: kSupportBlue,
                  fontSize: 12,
                  decoration: TextDecoration.underline,
                  decorationColor: kSupportBlue)),
        ),
      ),
    ]);
  }

  Widget _connecting() {
    return Column(children: [
      const SizedBox(height: 44),
      const SizedBox(
          width: 42,
          height: 42,
          child:
              CircularProgressIndicator(color: kSupportBlue, strokeWidth: 4)),
      const SizedBox(height: 22),
      SupportTitle(translate('support-guest-connecting')),
      _Subtitle(translate('support-guest-wait')),
      const Spacer(),
      SupportButton(
        label: translate('Cancel'),
        isPrimary: false,
        onPressed: () {
          bind.supportGuestClose();
          _poller.poll();
        },
      ),
      const SizedBox(height: 10),
    ]);
  }

  Widget _ended() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 60),
      SupportTitle(translate('support-guest-ended')),
      _Subtitle(translate('support-guest-ended-tip')),
      const Spacer(),
      SupportButton(label: translate('Close'), onPressed: closeSupport),
      const SizedBox(height: 10),
    ]);
  }

  Widget _controlled() {
    return DragToMoveArea(
      child: SupportControlled(
        icon: loadIcon(26),
        seconds: _state.seconds,
        isReconnecting: _state.status == SupportGuestStatus.reconnecting,
        notice: _rdpNotice,
        translate: translate,
        onEnd: () => bind.supportGuestClose(),
        onAllow: _allowElevation,
        onDecline: _declineElevation,
      ),
    );
  }
}

class _TitleBar extends StatelessWidget {
  final String version;
  const _TitleBar({Key? key, required this.version}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (kUseCompatibleUiMode) return const SizedBox.shrink();
    return SizedBox(
      height: 32,
      child: Row(children: [
        Expanded(
          child: DragToMoveArea(
            child: Row(children: [
              const SizedBox(width: 10),
              loadIcon(16),
              const SizedBox(width: 7),
              Flexible(
                child: AppTitle(
                  name: bind.mainGetAppNameSync(),
                  version: version,
                  fontSize: 12,
                ),
              ),
            ]),
          ),
        ),
        _windowButton(Icons.remove, () => windowManager.minimize()),
        _windowButton(Icons.close, closeSupport),
      ]),
    );
  }

  Widget _windowButton(IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: SizedBox(
            width: 40,
            height: 32,
            child: Icon(icon, size: 16, color: kSupportSubtle)),
      );
}

class _Subtitle extends StatelessWidget {
  final String text;
  const _Subtitle(this.text, {Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(text, style: const TextStyle(color: kSupportSubtle)));
}
