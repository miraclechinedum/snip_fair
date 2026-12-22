part of 'disputes_cubit.dart';

class DisputesState extends Equatable {
  const DisputesState._({
    this.disputes = const [],
    this.isLoading = false,
    this.hasLoaded = false,
    this.errorMessage,
    this.query = '',
    this.status,
    this.priority,
  });

  const DisputesState.initial() : this._();

  /// Every dispute of the signed-in user (all pages).
  final List<Dispute> disputes;
  final bool isLoading;

  /// A fetch has finished (successfully or not) at least once.
  final bool hasLoaded;
  final String? errorMessage;

  /// Client-side search and filters over [disputes].
  final String query;
  final String? status;
  final String? priority;

  bool get hasFilters =>
      query.trim().isNotEmpty || status != null || priority != null;

  DisputesState copyWith({
    List<Dispute>? disputes,
    bool? isLoading,
    bool? hasLoaded,
    String? errorMessage,
    bool clearError = false,
    String? query,
    String? status,
    bool clearStatus = false,
    String? priority,
    bool clearPriority = false,
  }) {
    return DisputesState._(
      disputes: disputes ?? this.disputes,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      query: query ?? this.query,
      status: clearStatus ? null : status ?? this.status,
      priority: clearPriority ? null : priority ?? this.priority,
    );
  }

  @override
  List<Object?> get props =>
      [disputes, isLoading, hasLoaded, errorMessage, query, status, priority];
}
