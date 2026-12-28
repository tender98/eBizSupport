import 'dart:async';
import 'dart:convert';

/// Digits of a one-time support code.
const kSupportCodeLength = 9;

const _kPollInterval = Duration(milliseconds: 300);


enum SupportGuestStatus {
  idle,
  connecting,
  controlled,

  /// The connection was lost, and the agent may come back.
  reconnecting,
  ended;

  /// The support has started and nobody has ended it.
  bool get isSupported => this == controlled || this == reconnecting;
}

/// What the supported person sees. Mirrors `src/support/guest.rs`.
class SupportGuestState {
  final SupportGuestStatus status;

  /// `network`, `not_found` or `mismatch` if the last attempt failed.
  final String? error;
  final int seconds;

  /// Needed to ask for elevation while there is a connection.
  final int? connectionId;

  /// The support would stop if the person closed their remote desktop.
  final bool endsWithRemoteDesktop;

  const SupportGuestState({
    this.status = SupportGuestStatus.idle,
    this.error,
    this.seconds = 0,
    this.connectionId,
    this.endsWithRemoteDesktop = false,
  });

  factory SupportGuestState.fromJson(String source) {
    final Map<String, dynamic> json = jsonDecode(source);
    return SupportGuestState(
      status: SupportGuestStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => SupportGuestStatus.idle),
      error: json['error'],
      seconds: json['seconds'] ?? 0,
      connectionId: json['connection_id'],
      endsWithRemoteDesktop: json['ends_with_remote_desktop'] ?? false,
    );
  }
}

/// Reads a state from the native side regularly and reports every change.
class SupportPoller {
  final String Function() read;
  final void Function(String json) onChanged;
  Timer? _timer;
  String? _last;

  SupportPoller({required this.read, required this.onChanged});

  void start() {
    _timer ??= Timer.periodic(_kPollInterval, (_) => poll());
  }

  /// Reads the state now, e.g. right after changing it.
  void poll() {
    final json = read();
    if (json == _last) return;
    _last = json;
    onChanged(json);
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// `482715306` -> `482 715 306`, which is easier to read out.
String formatSupportCode(String code) =>
    code.replaceAllMapped(RegExp(r'\d{3}(?=\d)'), (m) => '${m[0]} ');

/// `m:ss`, or `h:mm:ss` from one hour on.
String formatSupportDuration(int seconds) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = seconds ~/ 3600;
  final m = seconds % 3600 ~/ 60;
  final s = seconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}
