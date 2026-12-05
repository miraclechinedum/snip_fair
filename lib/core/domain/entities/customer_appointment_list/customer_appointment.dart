import 'package:snip_fair/core/domain/entities/appointment_lifecycle/counterparty_block_state.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/utils/json_coercion.dart';
import 'package:snip_fair/core/domain/entities/apointment/customer.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/stylist.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/appointment_card_payment.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/portfolio.dart';

export 'package:snip_fair/core/domain/entities/customer_appointment_list/appointment_card_payment.dart';

part 'customer_appointment.g.dart';

double? _doubleOrNull(dynamic v) => toNumOrNull(v)?.toDouble();

@JsonSerializable()
class CustomerAppointment {

  CustomerAppointment({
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
    this.stylist,
    this.portfolio,
    this.customer,
    this.distanceFromStylist,
    this.tipAmount,
    this.tippedAt,
    this.cardPayment,
    this.lifecycle,
    this.counterpartyIdentityVerified,
    this.counterpartyBlockState,
  });

  /// The generated mapping, plus the optional `card_payment` of an unpaid
  /// card booking (read tolerantly, so older payloads still parse).
  factory CustomerAppointment.fromJson(Map<String, dynamic> json) =>
      _$CustomerAppointmentFromJson(json)
        ..cardPayment = AppointmentCardPayment.tryParse(json['card_payment']);
  int? id;
  @JsonKey(name: 'stylist_id', fromJson: toStringOrNull)
  String? stylistId;
  @JsonKey(name: 'customer_id')
  dynamic customerId;
  @JsonKey(name: 'booking_id')
  dynamic bookingId;
  @JsonKey(name: 'portfolio_id')
  dynamic portfolioId;
  double? amount;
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
  Stylist? stylist;
  Portfolio? portfolio;
  Customer? customer;
  @JsonKey(name: 'distance_from_stylist')
  String? distanceFromStylist;
  /// Laravel sends decimals as strings (`"25.00"`) or numbers.
  @JsonKey(name: 'tip_amount', fromJson: _doubleOrNull)
  double? tipAmount;
  @JsonKey(name: 'tipped_at')
  DateTime? tippedAt;

  /// Lifecycle v1/v2 state and the actions the customer may take. Null on
  /// older backends (then the status-based UI applies).
  @JsonKey(fromJson: lifecycleFromJson, toJson: lifecycleToJson)
  AppointmentLifecycle? lifecycle;

  /// Whether the stylist's identity is verified (server's word only).
  @JsonKey(name: 'counterparty_identity_verified', fromJson: parseFlexibleBool)
  bool? counterpartyIdentityVerified;

  /// none | blocked_by_me | blocked_by_them, relative to the signed-in
  /// participant (see [blockState]).
  @JsonKey(name: 'counterparty_block_state')
  String? counterpartyBlockState;

  CounterpartyBlockState get blockState =>
      CounterpartyBlockState.parse(counterpartyBlockState);

  /// What happened to the card payment of this booking while it is unpaid
  /// (`processing`); null for every other booking.
  @JsonKey(includeFromJson: false, includeToJson: false)
  AppointmentCardPayment? cardPayment;

  bool get hasBeenTipped => tippedAt != null;

  Map<String, dynamic> toJson() => _$CustomerAppointmentToJson(this);
}
