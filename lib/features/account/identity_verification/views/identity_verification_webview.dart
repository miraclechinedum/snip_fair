import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// Whether [target] may load inside the verification web view: https on
/// exactly the host of the provider's `redirect_url`.
bool isAllowedVerificationUrl(Uri allowed, Uri target) =>
    target.scheme == 'https' &&
    target.host.toLowerCase() == allowed.host.toLowerCase();

/// Opens the provider's hosted page in an in-app web view restricted to its
/// host. Leaving that host (e.g. the provider's "return to app" link) ends
/// the flow and closes the page; the caller then re-reads the status.
Future<void> openVerificationWebView(BuildContext context, Uri url) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => IdentityVerificationWebView(url: url),
    ),
  );
}

class IdentityVerificationWebView extends StatefulWidget {
  const IdentityVerificationWebView({required this.url, super.key});

  final Uri url;

  @override
  State<IdentityVerificationWebView> createState() =>
      _IdentityVerificationWebViewState();
}

class _IdentityVerificationWebViewState
    extends State<IdentityVerificationWebView> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }
    _controller = WebViewController.fromPlatformCreationParams(
      params,
      // The selfie step needs the camera, on the provider's host only.
      onPermissionRequest: (request) => request.grant(),
    )
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final target = Uri.tryParse(request.url);
            if (target != null &&
                isAllowedVerificationUrl(widget.url, target)) {
              return NavigationDecision.navigate;
            }
            _close();
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadRequest(widget.url);
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify your identity'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: _close,
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}
