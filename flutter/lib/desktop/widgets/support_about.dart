import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/support_controls.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where the source of every version that was given away can be downloaded.
const kSupportSourceUrl =
    'https://github.com/tender98/eBizSupport/releases';

/// A copy of `LICENCE`. The AGPL-3.0 has to be given along with the program.
const kSupportLicenseAsset = 'assets/agpl-3.0.txt';

const _kOriginalName = 'RustDesk';
const _kCopyright = 'Copyright © Purslane Tech Pte. Ltd.\nModified by eBizTown';

/// Joins the lines of each paragraph, which are too long for the window.
String unwrapLicense(String text) => text
    .trim()
    .split(RegExp(r'(?:\r?\n[ \t]*){2,}'))
    .map((paragraph) => paragraph.trim().split(RegExp(r'\s*\n\s*')).join(' '))
    .join('\n\n');

/// The version without the day and the count of our build.
String originalVersion(String version) => version.split('.').take(3).join('.');

/// Tells what the program is made of: the version, the license and the source.
class SupportAbout extends StatelessWidget {
  final String appName;
  final String version;
  final String Function(String) translate;
  final VoidCallback onLicense;
  final VoidCallback onBack;

  const SupportAbout({
    Key? key,
    required this.appName,
    required this.version,
    required this.translate,
    required this.onLicense,
    required this.onBack,
  }) : super(key: key);

  /// The translations cannot name RustDesk, it is replaced with our name there.
  String get _origin => translate('support-about-origin')
      .replaceAll('{name}', _kOriginalName)
      .replaceAll('{version}', originalVersion(version));

  Future<void> _openSource(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(kSupportSourceUrl));
    } on PlatformException catch (e) {
      debugPrint('Failed to open the source page: $e');
    }
    if (opened) return;
    messenger.showSnackBar(
        const SnackBar(content: SelectableText(kSupportSourceUrl)));
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      SupportTitle(translate('support-about')),
      const SizedBox(height: 4),
      Expanded(
        child: SelectionArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$appName $version',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final text in [
                  _origin,
                  _kCopyright,
                  translate('support-about-license')
                ])
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(text, style: kSupportSmallText),
                  ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: Tooltip(
            message: kSupportSourceUrl,
            child: SupportButton(
              label: translate('support-about-source'),
              isPrimary: false,
              onPressed: () => _openSource(context),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SupportButton(
            label: translate('support-about-license-text'),
            isPrimary: false,
            onPressed: onLicense,
          ),
        ),
      ]),
      const SizedBox(height: 8),
      SupportButton(label: translate('support-about-back'), onPressed: onBack),
    ]);
  }
}

/// The whole text of the license, readable without the internet.
class SupportLicense extends StatefulWidget {
  final String Function(String) translate;
  final VoidCallback onBack;

  const SupportLicense(
      {Key? key, required this.translate, required this.onBack})
      : super(key: key);

  @override
  State<SupportLicense> createState() => _SupportLicenseState();
}

class _SupportLicenseState extends State<SupportLicense> {
  final _scrollController = ScrollController();
  final _text = rootBundle.loadString(kSupportLicenseAsset).then(unwrapLicense);

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      SupportTitle(widget.translate('support-about-license-text')),
      const SizedBox(height: 10),
      Expanded(
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border.all(color: kSupportLine),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
              child: FutureBuilder<String>(
                future: _text,
                builder: (context, snapshot) => SelectionArea(
                    child: Text(snapshot.data ?? '', style: kSupportSmallText)),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      SupportButton(
          label: widget.translate('support-about-back'),
          onPressed: widget.onBack),
    ]);
  }
}
