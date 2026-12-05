import 'package:snip_fair/core/domain/entities/appointment_lifecycle/counterparty_block_state.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/apointment/proof.dart';
import 'package:snip_fair/core/domain/entities/apointment/stylist.dart';
import 'package:snip_fair/core/domain/entities/apointment/customer.dart';
import 'package:snip_fair/core/domain/entities/apointment/portfolio.dart';


part 'appointment.g.dart';

@JsonSerializable()
class StylistAppointment {

  StylistAppointment({
    this.id,
    this.stylistId,
    this.customerId,
    this.bookingId,
    this.portfolioId,
    this.amount,
    this.duration,
    this.extra,
    this.appointmentCode,
    this.completionCode,
    this.status,
    this.deletedAt,
    this.createdAt,
    this.updatedAt,
    this.appointmentDate,
    this.appointmentTime,
    this.stylistNote,
    this.serviceNotes,
    this.completedAt,
    this.appointmentDateTime,
    this.customer,
    this.stylist,
    this.portfolio,
    this.proof,
    this.disputes,
    this.lifecycle,
    this.counterpartyIdentityVerified,
    this.counterpartyBlockState,
  });

  factory StylistAppointment.fromJson(Map<String, dynamic> json) {
    return _$StylistAppointmentFromJson(json);
  }
  int? id;
  @JsonKey(name: 'stylist_id')
  dynamic stylistId;
  @JsonKey(name: 'customer_id')
  dynamic customerId;
  @JsonKey(name: 'booking_id')
  dynamic bookingId;
  @JsonKey(name: 'portfolio_id')
  dynamic portfolioId;
  int? amount;
  String? duration;
  dynamic extra;
  @JsonKey(name: 'appointment_code')
  String? appointmentCode;
  @JsonKey(name: 'completion_code')
  String? completionCode;
  String? status;
  @JsonKey(name: 'deleted_at')
  dynamic deletedAt;
  @JsonKey(name: 'created_at')
  DateTime? createdAt;
  @JsonKey(name: 'updated_at')
  DateTime? updatedAt;
  @JsonKey(name: 'appointment_date')
  String? appointmentDate;
  @JsonKey(name: 'appointment_time')
  String? appointmentTime;
  @JsonKey(name: 'stylist_note')
  dynamic stylistNote;
  @JsonKey(name: 'service_notes')
  String? serviceNotes;
  @JsonKey(name: 'completed_at')
  dynamic completedAt;
  @JsonKey(name: 'appointment_date_time')
  DateTime? appointmentDateTime;
  Customer? customer;
  Stylist? stylist;
  Portfolio? portfolio;
  Proof? proof;
  List<dynamic>? disputes;

  /// Lifecycle v1/v2 state and the actions the stylist may take. Null on
  /// older backends (then the status-based UI applies).
  @JsonKey(fromJson: lifecycleFromJson, toJson: lifecycleToJson)
  AppointmentLifecycle? lifecycle;

  /// Whether the customer's identity is verified (server's word only).
  @JsonKey(name: 'counterparty_identity_verified', fromJson: parseFlexibleBool)
  bool? counterpartyIdentityVerified;

  /// none | blocked_by_me | blocked_by_them, relative to the signed-in
  /// participant (see [blockState]).
  @JsonKey(name: 'counterparty_block_state')
  String? counterpartyBlockState;

  CounterpartyBlockState get blockState =>
      CounterpartyBlockState.parse(counterpartyBlockState);

  Map<String, dynamic> toJson() => _$StylistAppointmentToJson(this);
}
