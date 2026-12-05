import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/services/web_session_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:snip_fair/core/presentation/widgets/custom_appbar.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// Shows a page of the Snipfair website (support, disputes) signed in.
///
/// The URL carries a one-time `session_code` from
/// `POST /user/web-session-code` — never the API token (except against an
/// older backend without that endpoint, see [WebSessionService]). Navigation
/// is limited to the website's own host(s); other links open outside the
/// app, so the page's JavaScript only ever runs for Snipfair pages.
class SupportWebViewWidget extends StatefulWidget {
  const SupportWebViewWidget({
    required this.webPath,
    this.title = 'Support',
    super.key,
  });

  /// Path on the website, e.g. `support` or `disputes`.
  final String webPath;
  final String title;

  @override
  State<SupportWebViewWidget> createState() => _SupportWebViewWidgetState();
}

class _SupportWebViewWidgetState extends State<SupportWebViewWidget> {
  WebViewController? _controller;
  bool _isLoading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _initializeWebView();
  }

  Future<void> _initializeWebView() async {
    setState(() {
      _isLoading = true;
      _failed = false;
    });
    final service = getIt<WebSessionService>();
    final url = await service.authenticatedUrl(widget.webPath);
    if (!mounted) return;
    if (url == null) {
      setState(() {
        _isLoading = false;
        _failed = true;
      });
      return;
    }
    final webBase = service.webBase;

    // Create controller with platform-specific parameters
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final controller = WebViewController.fromPlatformCreationParams(params)
      // The website needs JavaScript; it only runs for allow-listed hosts.
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (isAllowedWebViewNavigation(request.url, webBase)) {
              return NavigationDecision.navigate;
            }
            final external = Uri.tryParse(request.url);
            if (external != null &&
                (external.scheme == 'https' ||
                    external.scheme == 'mailto' ||
                    external.scheme == 'tel')) {
              unawaited(
                launchUrl(external, mode: LaunchMode.externalApplication),
              );
            }
            return NavigationDecision.prevent;
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
        ),
      );
    // Enable file picking on Android
    if (controller.platform is AndroidWebViewController) {
      (controller.platform as AndroidWebViewController)
          .setOnShowFileSelector(_androidFilePicker);
    }
    setState(() => _controller = controller);

    // The session code is single-use; the website sets its own cookie.
    await controller.loadRequest(url);
  }

  /// Execute custom JavaScript with query selectors
  Future<void> _executeCustomScripts() async {
    await _controller?.runJavaScript('''
      const main = document.querySelector('main');
      if (main) {
        // Clone main element
        const mainClone = main.cloneNode(true);
        
        // Clear body and add only main
        document.body.innerHTML = '';
        document.body.appendChild(mainClone);
        
        // Style for full display
        document.body.style.margin = '0';
        document.body.style.padding = '0';
        mainClone.style.width = '100%';
        mainClone.style.minHeight = '100vh';
      }
    ''');
  }

  Future<List<String>> _androidFilePicker(FileSelectorParams params) async {
    if (params.acceptTypes.any((type) => true)) {
      final picker = ImagePicker();
      final photo = await picker.pickImage(source: ImageSource.gallery);

      if (photo == null) {
        return [];
      }

      final imageData = await photo.readAsBytes();
      final decodedImage = image.decodeImage(imageData)!;
      final scaledImage = image.copyResize(decodedImage, width: 500);
      final jpg = image.encodeJpg(scaledImage, quality: 90);

      final filePath = (await getTemporaryDirectory()).uri.resolve(
            './image_${DateTime.now().microsecondsSinceEpoch}.jpg',
          );
      final file = await File.fromUri(filePath).create(recursive: true);
      await file.writeAsBytes(jpg, flush: true);

      return [file.uri.toString()];
    }

    return [];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppBar(
        title: widget.title,
      ),
      body: Stack(
        children: [
          if (_controller != null) WebViewWidget(controller: _controller!),
          if (_failed)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      "We couldn't open this page. Please check your "
                      'connection and try again.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _initializeWebView,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          if (_isLoading) const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}
