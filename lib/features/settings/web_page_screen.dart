import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/settings_widgets.dart';

/// A web page opened inside the app instead of the external browser.
/// Used by the support screen so the donation page stays over the app.
class WebPageScreen extends StatefulWidget {
  const WebPageScreen({super.key, required this.url, required this.title});

  final String url;
  final String title;

  @override
  State<WebPageScreen> createState() => _WebPageScreenState();
}

/// Custom schemes the WebView cannot follow itself (bank apps, SBP deeplinks).
/// Dart forwards those to the platform, which starts the matching app.
const MethodChannel _externalIntentChannel = MethodChannel(
  'zangetsu/external_intent',
);

/// Schemes the page itself is allowed to navigate to inside the WebView.
const _inAppSchemes = {'http', 'https', 'about', 'data', 'javascript', 'blob'};

/// Payment pages often open the bank with `window.open(...)` or a
/// `target="_blank"` link. A bare WebView just drops those, so the reader taps
/// the bank button and nothing happens. Rewrite both to a normal same-frame
/// navigation — the NavigationDelegate above then hands the deeplink to
/// Android.
const String _openInPlaceJs = r'''
(function () {
  if (window.__hataruInPlace) return;
  window.__hataruInPlace = true;
  var origOpen = window.open;
  window.open = function (url) {
    var u = url == null ? '' : String(url);
    if (u && u !== 'about:blank' && u.indexOf('javascript:') !== 0) {
      window.location.href = u;
    }
    return null;
  };
  document.addEventListener('click', function (e) {
    var el = e.target;
    while (el && el.tagName !== 'A') { el = el.parentElement; }
    if (el && el.target && el.target !== '_self') { el.target = '_self'; }
  }, true);
})();
''';

class _WebPageScreenState extends State<WebPageScreen> {
  late final WebViewController _controller;
  bool _loading = true;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final scheme =
                Uri.tryParse(request.url)?.scheme.toLowerCase() ?? '';
            if (_inAppSchemes.contains(scheme)) {
              return NavigationDecision.navigate;
            }
            // A bank / payment deeplink (sberbank://, intent://…, …) — hand it
            // to Android so the payment app opens instead of a dead click.
            _externalIntentChannel.invokeMethod<bool>('open', {
              'url': request.url,
            });
            return NavigationDecision.prevent;
          },
          onProgress: (value) {
            if (!mounted) return;
            setState(() {
              _progress = value / 100;
              if (value >= 100) _loading = false;
            });
          },
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() => _loading = true);
          },
          onPageFinished: (_) async {
            if (!mounted) return;
            setState(() => _loading = false);
            await _controller.runJavaScript(_openInPlaceJs);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(widget.title),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading)
            LinearProgressIndicator(
              value: _progress > 0 ? _progress : null,
              minHeight: 2,
              backgroundColor: Colors.transparent,
              color: AppColors.accent,
            ),
        ],
      ),
    );
  }
}
