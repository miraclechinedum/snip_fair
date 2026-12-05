part of 'explore_cubit.dart';

/// What the Explore page as a whole is showing.
enum ExplorePageStatus {
  /// First load in progress and nothing to show yet.
  loading,

  /// At least one section has results.
  content,

  /// Some sections have results; at least one other failed.
  partialError,

  /// Every request succeeded and none returned anything.
  empty,

  /// Nothing to show and at least one request failed.
  error,
}

class ExploreState extends Equatable {
  const ExploreState._({
    required this.topRated,
    required this.mostPopular,
    required this.cheapStylists,
    required this.nearByStylists,
    required this.experiencedStylists,
    required this.trendingServices,
  });

  const ExploreState.initial()
      : topRated = const ProcessState.init(null),
        mostPopular = const ProcessState.init(null),
        cheapStylists = const ProcessState.init(null),
        experiencedStylists = const ProcessState.init(null),
        trendingServices = const ProcessState.init(null),
        nearByStylists = const ProcessState.init(null);

  final ProcessState<StylistList> topRated;
  final ProcessState<StylistList> mostPopular;
  final ProcessState<StylistList> cheapStylists;
  final ProcessState<StylistList> nearByStylists;
  final ProcessState<StylistList> experiencedStylists;
  final ProcessState<List<SellerPortfolio>> trendingServices;

  ExploreState copyWith({
    ProcessState<StylistList>? topRated,
    ProcessState<StylistList>? mostPopular,
    ProcessState<StylistList>? cheapStylists,
    ProcessState<StylistList>? nearByStylists,
    ProcessState<StylistList>? experiencedStylists,
    ProcessState<List<SellerPortfolio>>? trendingServices,
  }) {
    return ExploreState._(
      topRated: topRated ?? this.topRated,
      mostPopular: mostPopular ?? this.mostPopular,
      cheapStylists: cheapStylists ?? this.cheapStylists,
      nearByStylists: nearByStylists ?? this.nearByStylists,
      experiencedStylists: experiencedStylists ?? this.experiencedStylists,
      trendingServices: trendingServices ?? this.trendingServices,
    );
  }

  /// The requests behind the sections the Explore page shows.
  List<ProcessState<Object?>> get _shown => [
        trendingServices,
        topRated,
        nearByStylists,
        mostPopular,
      ];

  /// Whether any shown section has at least one stylist or style to show.
  bool get hasContent =>
      (trendingServices.data?.isNotEmpty ?? false) ||
      [topRated, nearByStylists, mostPopular]
          .any((s) => s.data?.data?.isNotEmpty ?? false);

  /// The overall page status, so the page is never blank without a reason.
  ExplorePageStatus get pageStatus {
    if (_shown.any((s) => s.isLoading)) {
      return hasContent ? ExplorePageStatus.content : ExplorePageStatus.loading;
    }
    if (_shown.every((s) => s.isIdle)) return ExplorePageStatus.loading;
    final failed = _shown.any((s) => s.hasError);
    if (hasContent) {
      return failed
          ? ExplorePageStatus.partialError
          : ExplorePageStatus.content;
    }
    return failed ? ExplorePageStatus.error : ExplorePageStatus.empty;
  }

  /// The first failure among the shown sections, for the error message.
  Object? get firstError =>
      _shown.where((s) => s.hasError).map((s) => s.error).firstOrNull;

  @override
  List<Object> get props => [
        topRated,
        mostPopular,
        cheapStylists,
        nearByStylists,
        experiencedStylists,
        trendingServices,
      ];
}
