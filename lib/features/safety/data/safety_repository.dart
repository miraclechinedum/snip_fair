import 'package:dio/dio.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/data/datasources/remote/base_remote_source.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';

/// The safety endpoints (SAFETY_ARCHITECTURE.md §4: "Safety reports, help,
/// blocking", "Share Appointment", "Appointment-bound location",
/// "Check-ins").
abstract class SafetyRepository {
  Future<ApiResult<EmergencyInfo>> getEmergencyInfo();

  /// `POST /safety/appointments/{id}/help`; the case reference.
  Future<ApiResult<String?>> requestHelp(
    String appointmentId, {
    String? message,
  });

  Future<ApiResult<CreatedSafetyReport>> submitReport(SafetyReportDraft draft);
  Future<ApiResult<List<SafetyReportSummary>>> getReports();
  Future<ApiResult<SafetyReportDetail>> getReport(String reference);

  /// `POST .../shares`: a new read-only link. No options: the backend decides
  /// what the recipient sees (address, and live location only with this
  /// appointment's explicit location-sharing consent).
  Future<ApiResult<CreatedAppointmentShare>> createShare(String appointmentId);
  Future<ApiResult<List<AppointmentShare>>> getShares(String appointmentId);
  Future<ApiResult<bool>> revokeShare(String appointmentId, String shareId);

  /// `DELETE .../shares`: revokes every live link the caller created for the
  /// appointment; how many were revoked.
  Future<ApiResult<int>> revokeAllShares(String appointmentId);

  /// `POST .../location/sharing` with `start` (the explicit consent) or
  /// `stop`; whether sharing is now on.
  Future<ApiResult<bool>> setLocationSharing(
    String appointmentId, {
    required bool start,
  });
  Future<ApiResult<bool>> sendLocation(String appointmentId, LocationFix fix);
  Future<ApiResult<AppointmentLocationSnapshot>> getLocation(
    String appointmentId,
  );

  Future<ApiResult<List<PendingCheckin>>> getPendingCheckins(
    String appointmentId,
  );
  Future<ApiResult<CheckinResult>> respondToCheckin(
    String appointmentId,
    String checkinId, {
    required CheckinResponseKind response,
    int? extendMinutes,
  });

  Future<ApiResult<List<BlockedUser>>> getBlockedUsers();
  Future<ApiResult<bool>> blockUser(String userId, {String? reason});
  Future<ApiResult<bool>> unblockUser(String userId);
}

abstract final class SafetyPath {
  static const emergencyInfo = '/safety/emergency-info';
  static const reports = '/safety/reports';
  static String report(String reference) =>
      '/safety/reports/${Uri.encodeComponent(reference)}';
  static String help(String appointmentId) =>
      '/safety/appointments/${Uri.encodeComponent(appointmentId)}/help';
  static String shares(String appointmentId) =>
      '/appointments/${Uri.encodeComponent(appointmentId)}/shares';
  static String share(String appointmentId, String shareId) =>
      '${shares(appointmentId)}/${Uri.encodeComponent(shareId)}';
  static String publicShare(String token) =>
      '/public/appointment-shares/${Uri.encodeComponent(token)}';
  static String locationSharing(String appointmentId) =>
      '/appointments/${Uri.encodeComponent(appointmentId)}/location/sharing';
  static String location(String appointmentId) =>
      '/appointments/${Uri.encodeComponent(appointmentId)}/location';
  static String pendingCheckins(String appointmentId) =>
      '/appointments/${Uri.encodeComponent(appointmentId)}/checkins/pending';
  static String respondCheckin(String appointmentId, String checkinId) =>
      '/appointments/${Uri.encodeComponent(appointmentId)}/checkins/'
      '${Uri.encodeComponent(checkinId)}/respond';
  static const blocks = '/blocks';
  static String block(String userId) =>
      '/blocks/${Uri.encodeComponent(userId)}';
}

/// The share token is the last path segment of the share URL
/// (`{base}/s/{token}`); null when the URL has no usable segment.
String? shareTokenFromUrl(String url) {
  final uri = Uri.tryParse(url);
  final segments = uri?.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments == null || segments.isEmpty) return null;
  return segments.last;
}

/// Builds the multipart body of `POST /safety/reports`. Evidence goes as
/// `evidence[]`; optional ids only when known.
Future<FormData> buildSafetyReportFormData(SafetyReportDraft draft) async {
  final formData = FormData()
    ..fields.add(MapEntry('category', draft.category.apiValue))
    ..fields.add(MapEntry('description', draft.description.trim()));
  final appointmentId = draft.appointmentId?.trim();
  if (appointmentId != null && appointmentId.isNotEmpty) {
    formData.fields.add(MapEntry('appointment_id', appointmentId));
  }
  final reportedUserId = draft.reportedUserId?.trim();
  if (reportedUserId != null && reportedUserId.isNotEmpty) {
    formData.fields.add(MapEntry('reported_user_id', reportedUserId));
  }
  for (final path in draft.evidencePaths) {
    formData.files.add(
      MapEntry(
        'evidence[]',
        await MultipartFile.fromFile(path, filename: path.split('/').last),
      ),
    );
  }
  return formData;
}

@LazySingleton(as: SafetyRepository)
class SafetyRemoteSource extends BaseRemoteSource implements SafetyRepository {
  HttpService get _http => getIt<HttpService>();

  /// Last emergency info the server gave, so the sheet opens with it.
  static EmergencyInfo? _cachedEmergencyInfo;
  static EmergencyInfo get lastKnownEmergencyInfo =>
      _cachedEmergencyInfo ?? EmergencyInfo.fallback;

  @override
  Future<ApiResult<EmergencyInfo>> getEmergencyInfo() => run(() async {
        final response = await _http
            .client(requireAuth: false, optionalAuth: true)
            .get<Object?>(
              SafetyPath.emergencyInfo,
              options: Options(
                // The sheet already shows the built-in numbers; never hang.
                sendTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 8),
              ),
            );
        final info = EmergencyInfo.fromJson(response.data);
        _cachedEmergencyInfo = info;
        return ApiResult.success(data: info);
      });

  @override
  Future<ApiResult<String?>> requestHelp(
    String appointmentId, {
    String? message,
  }) =>
      run(() async {
        final text = message?.trim();
        final response = await _http.client().post<Object?>(
          SafetyPath.help(appointmentId),
          data: {
            if (text != null && text.isNotEmpty) 'message': text,
          },
        );
        return ApiResult.success(
          data: safetyString(safetyDataObject(response.data)['reference']),
        );
      });

  @override
  Future<ApiResult<CreatedSafetyReport>> submitReport(
    SafetyReportDraft draft,
  ) =>
      run(() async {
        final formData = await buildSafetyReportFormData(draft);
        final response = await _http
            .client(isFormDataRequest: true)
            .post<Object?>(SafetyPath.reports, data: formData);
        return ApiResult.success(
          data: CreatedSafetyReport.fromJson(response.data),
        );
      });

  @override
  Future<ApiResult<List<SafetyReportSummary>>> getReports() => run(() async {
        final response =
            await _http.retryingClient().get<Object?>(SafetyPath.reports);
        return ApiResult.success(
          data: safetyDataList(response.data)
              .map(SafetyReportSummary.fromJson)
              .whereType<SafetyReportSummary>()
              .toList(),
        );
      });

  @override
  Future<ApiResult<SafetyReportDetail>> getReport(String reference) =>
      run(() async {
        final response = await _http
            .retryingClient()
            .get<Object?>(SafetyPath.report(reference));
        return ApiResult.success(
          data:
              SafetyReportDetail.fromJson(response.data, reference: reference),
        );
      });

  @override
  Future<ApiResult<CreatedAppointmentShare>> createShare(
    String appointmentId,
  ) =>
      run(() async {
        final response = await _http
            .client()
            .post<Object?>(SafetyPath.shares(appointmentId));
        final share = CreatedAppointmentShare.fromJson(response.data);
        if (share == null) {
          throw StateError('Share created without a link');
        }
        return ApiResult.success(data: share);
      });

  @override
  Future<ApiResult<List<AppointmentShare>>> getShares(String appointmentId) =>
      run(() async {
        final response = await _http
            .retryingClient()
            .get<Object?>(SafetyPath.shares(appointmentId));
        return ApiResult.success(
          data: safetyDataList(response.data)
              .map(AppointmentShare.fromJson)
              .whereType<AppointmentShare>()
              .toList(),
        );
      });

  @override
  Future<ApiResult<bool>> revokeShare(String appointmentId, String shareId) =>
      run(() async {
        await _http
            .client()
            .delete<Object?>(SafetyPath.share(appointmentId, shareId));
        return const ApiResult.success(data: true);
      });

  @override
  Future<ApiResult<int>> revokeAllShares(String appointmentId) => run(() async {
        final response = await _http
            .client()
            .delete<Object?>(SafetyPath.shares(appointmentId));
        return ApiResult.success(
          data: safetyInt(safetyDataObject(response.data)['revoked']) ?? 0,
        );
      });

  @override
  Future<ApiResult<bool>> setLocationSharing(
    String appointmentId, {
    required bool start,
  }) =>
      run(() async {
        final response = await _http.client().post<Object?>(
          SafetyPath.locationSharing(appointmentId),
          data: {'action': start ? 'start' : 'stop'},
        );
        final data = safetyDataObject(response.data);
        return ApiResult.success(
          data: safetyBool(data['sharing'], fallback: start),
        );
      });

  @override
  Future<ApiResult<bool>> sendLocation(String appointmentId, LocationFix fix) =>
      run(() async {
        // Never the retrying client: the next ping is the retry.
        await _http.client().post<Object?>(
              SafetyPath.location(appointmentId),
              data: fix.toJson(),
            );
        return const ApiResult.success(data: true);
      });

  @override
  Future<ApiResult<AppointmentLocationSnapshot>> getLocation(
    String appointmentId,
  ) =>
      run(() async {
        // Polled: no retries (the next poll is the retry).
        final response = await _http
            .client()
            .get<Object?>(SafetyPath.location(appointmentId));
        return ApiResult.success(
          data: AppointmentLocationSnapshot.fromJson(
            response.data,
            fetchedAt: DateTime.now(),
          ),
        );
      });

  @override
  Future<ApiResult<List<PendingCheckin>>> getPendingCheckins(
    String appointmentId,
  ) =>
      run(() async {
        final response = await _http
            .client()
            .get<Object?>(SafetyPath.pendingCheckins(appointmentId));
        return ApiResult.success(
          data: safetyDataList(response.data)
              .map(PendingCheckin.fromJson)
              .whereType<PendingCheckin>()
              .toList(),
        );
      });

  @override
  Future<ApiResult<CheckinResult>> respondToCheckin(
    String appointmentId,
    String checkinId, {
    required CheckinResponseKind response,
    int? extendMinutes,
  }) =>
      run(() async {
        final result = await _http.client().post<Object?>(
          SafetyPath.respondCheckin(appointmentId, checkinId),
          data: {
            'response': response.apiValue,
            if (response == CheckinResponseKind.stillInProgress &&
                extendMinutes != null)
              'extend_minutes': extendMinutes,
          },
        );
        return ApiResult.success(data: CheckinResult.fromJson(result.data));
      });

  @override
  Future<ApiResult<List<BlockedUser>>> getBlockedUsers() => run(() async {
        final response =
            await _http.retryingClient().get<Object?>(SafetyPath.blocks);
        return ApiResult.success(
          data: safetyDataList(response.data)
              .map(BlockedUser.fromJson)
              .whereType<BlockedUser>()
              .toList(),
        );
      });

  @override
  Future<ApiResult<bool>> blockUser(String userId, {String? reason}) =>
      run(() async {
        final text = reason?.trim();
        await _http.client().post<Object?>(
          SafetyPath.blocks,
          data: {
            'user_id': int.tryParse(userId) ?? userId,
            if (text != null && text.isNotEmpty) 'reason': text,
          },
        );
        return const ApiResult.success(data: true);
      });

  @override
  Future<ApiResult<bool>> unblockUser(String userId) => run(() async {
        await _http.client().delete<Object?>(SafetyPath.block(userId));
        return const ApiResult.success(data: true);
      });
}
