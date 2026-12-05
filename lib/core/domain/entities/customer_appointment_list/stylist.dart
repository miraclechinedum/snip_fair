import 'package:json_annotation/json_annotation.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/stylist_profile.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/location_service.dart';


part 'stylist.g.dart';

@JsonSerializable()
class Stylist {

  Stylist({
    this.id,
    this.name,
    this.firstName,
    this.lastName,
    this.email,
    this.emailVerifiedAt,
    this.phoneVerifiedAt,
    this.phone,
    this.country,
    this.bio,
    this.type,
    this.role,
    this.avatar,
    this.lastLoginAt,
    this.status,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
    this.balance,
    this.isFeatured,
    this.useLocation,
    this.subscriptionStatus,
    this.availability,
    this.plan,
    this.locationService,
    this.stylistProfile,
    this.identityVerified,
  });

  factory Stylist.fromJson(Map<String, dynamic> json) {
    return _$StylistFromJson(json);
  }
  int? id;
  String? name;
  @JsonKey(name: 'first_name')
  String? firstName;
  @JsonKey(name: 'last_name')
  String? lastName;
  String? email;
  @JsonKey(name: 'email_verified_at')
  DateTime? emailVerifiedAt;
  @JsonKey(name: 'phone_verified_at')
  dynamic phoneVerifiedAt;
  String? phone;
  String? country;
  String? bio;
  String? type;
  String? role;
  String? avatar;
  @JsonKey(name: 'last_login_at')
  DateTime? lastLoginAt;
  String? status;
  @JsonKey(name: 'created_at')
  DateTime? createdAt;
  @JsonKey(name: 'updated_at')
  DateTime? updatedAt;
  @JsonKey(name: 'deleted_at')
  dynamic deletedAt;
  double? balance;
  @JsonKey(name: 'is_featured')
  bool? isFeatured;
  @JsonKey(name: 'use_location')
  bool? useLocation;
  @JsonKey(name: 'subscription_status')
  String? subscriptionStatus;
  bool? availability;
  String? plan;
  @JsonKey(name: 'location_service')
  LocationService? locationService;
  @JsonKey(name: 'stylist_profile')
  StylistProfile? stylistProfile;

  /// `identity_verified` from `CounterpartyUserResource`; only `true` earns
  /// a verified badge.
  @JsonKey(name: 'identity_verified', fromJson: parseFlexibleBool)
  bool? identityVerified;

  Map<String, dynamic> toJson() => _$StylistToJson(this);
}
