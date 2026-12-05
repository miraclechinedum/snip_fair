import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:injectable/injectable.dart' hide Environment;
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';

/// `POST /api/user/web-session-code` (SAFETY_ARCHITECTURE.md §4): a 60 s,
/// single-use code the website exchanges for a web session. Replaces putting
/// the API token in the web view URL.
const kWebSessionCodePath = '/user/web-session-code';

/// The Snipfair website's base URL for an API base URL: the API lives under
/// `/api` on the web host (`https://snipfair.com/api` →
/// `https://snipfair.com`). Parsed, never string-replaced (a host containing
/// "api" must not be mangled).
Uri webBaseUri(String apiHost) {
  final api = Uri.parse(apiHost);
  final segments = api.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.isNotEmpty && segments.last.toLowerCase() == 'api') {
    segments.removeLast();
  }
  return Uri(
    scheme: api.scheme,
    host: api.host,
    port: api.hasPort ? api.port : null,
    pathSegments: segments,
  );
}

/// The website base for the running environment.
Uri currentWebBaseUri() => webBaseUri(Environment().config.apiHost);

/// [webPath] (e.g. `disputes`) on [base] with [query].
Uri buildWebPageUrl(
  Uri base,
  String webPath, {
  Map<String, String> query = const {},
}) {
  final segments = [
    ...base.pathSegments.where((s) => s.isNotEmpty),
    ...webPath.split('/').where((s) => s.isNotEmpty),
  ];
  return base.replace(
    pathSegments: segments,
    queryParameters: query.isEmpty ? null : query,
  );
}

/// Hosts a web view may navigate to: the website's host and its `www.`
/// twin.
Set<String> webViewAllowedHosts(Uri base) {
  final host = base.host.toLowerCase();
  final bare = host.startsWith('www.') ? host.substring(4) : host;
  return {bare, 'www.$bare'};
}

/// Whether a web view showing the Snipfair site may load [url]: only the
/// website's own host(s), over its own scheme (https in production), plus
/// `about:blank`.
bool isAllowedWebViewNavigation(String url, Uri base) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.scheme == 'about') return uri.path == 'blank';
  if (uri.scheme != 'https' && uri.scheme != base.scheme) return false;
  return webViewAllowedHosts(base).contains(uri.host.toLowerCase());
}

/// Builds authenticated web-page URLs for in-app web views.
@LazySingleton()
class WebSessionService {
  WebSessionService(this._http)
      : _webBase = null,
        _readToken = null;

  /// Overrides for tests: the website base and the stored API token.
  WebSessionService.withOverrides(
    this._http, {
    Uri? webBase,
    String? Function()? readToken,
  })  : _webBase = webBase,
        _readToken = readToken;

  final HttpService _http;
  final Uri? _webBase;
  final String? Function()? _readToken;

  Uri get webBase => _webBase ?? currentWebBaseUri();

  String? _token() {
    final read = _readToken;
    if (read != null) return read();
    return (getIt.isRegistered<LocalKeyStorage>()
        ? getIt<LocalKeyStorage>().accessToken
        : null);
  }

  /// The URL to open [webPath] signed in, or null when it cannot be built
  /// (signed out, network or server error, endpoint missing). The caller
  /// then shows an error with Retry.
  ///
  /// Asks the backend for a one-time `session_code`. The API token itself
  /// is never put in a URL (no `?auth_token=` fallback): URLs end up in web
  /// server logs, browser history and Referer headers.
  Future<Uri?> authenticatedUrl(String webPath) async {
    final token = _token();
    if (token == null || token.isEmpty) return null;
    try {
      final response =
          await _http.client().post<Map<String, dynamic>>(kWebSessionCodePath);
      final data = response.data?['data'];
      final code = data is Map ? data['code']?.toString() : null;
      if (code == null || code.isEmpty) return null;
      return buildWebPageUrl(webBase, webPath, query: {'session_code': code});
    } on DioException catch (e) {
      log(
        'web-session-code failed: ${e.type.name} '
        '${e.response?.statusCode ?? ''}',
        name: 'WebSessionService',
      );
      return null;
    } catch (e) {
      log(
        'web-session-code failed: ${e.runtimeType}',
        name: 'WebSessionService',
      );
      return null;
    }
  }
}
