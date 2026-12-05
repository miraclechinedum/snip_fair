// ignore_for_file: invalid_annotation_target

import 'package:freezed_annotation/freezed_annotation.dart';

part 'stylist_profile.freezed.dart';
part 'stylist_profile.g.dart';

@freezed
sealed class StylistProfile with _$StylistProfile {
  factory StylistProfile({
    int? id,
    @JsonKey(name: 'user_id') String? userId,
    @JsonKey(name: 'business_name') String? businessName,
    @JsonKey(name: 'years_of_experience') int? yearsOfExperience,
    @JsonKey(name: 'identification_id') String? identificationId,
    @JsonKey(name: 'identification_file') String? identificationFile,
    /// The stylist's own payload: whether an ID document is on file
    /// (`identification_id` is masked, e.g. `****1234`).
    @JsonKey(name: 'has_identity_document') bool? hasIdentityDocument,
    @JsonKey(name: 'visits_count') int? visitsCount,
    String? status,
    @JsonKey(name: 'is_available') bool? isAvailable,
    @JsonKey(name: 'created_at') DateTime? createdAt,
    @JsonKey(name: 'updated_at') DateTime? updatedAt,
    dynamic banner,
    dynamic socials,
    dynamic works,
  }) = _StylistProfile;

  factory StylistProfile.fromJson(Map<String, dynamic> json) =>
      _$StylistProfileFromJson(json);
}

extension StylistIdentityDocument on StylistProfile? {
  /// Whether the stylist submitted an ID document for manual review:
  /// `has_identity_document` when the backend sends it, otherwise a
  /// (possibly masked) `identification_id`.
  bool get hasSubmittedIdentityDocument {
    final profile = this;
    if (profile == null) return false;
    final flag = profile.hasIdentityDocument;
    if (flag != null) return flag;
    final id = profile.identificationId?.trim() ?? '';
    return id.isNotEmpty;
  }
}
