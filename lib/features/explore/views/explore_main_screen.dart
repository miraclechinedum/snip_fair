import 'package:flutter_svg/svg.dart';
import 'package:iconsax/iconsax.dart';
import 'package:shimmer/shimmer.dart';
import 'package:flutter/material.dart';
import 'package:auto_route/auto_route.dart';
import 'package:snip_fair/gen/assets.gen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/theme/theme.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/features/explore/cubit/explore_cubit.dart';
import 'package:snip_fair/features/explore/widgets/top_stylist_card.dart';
import 'package:snip_fair/features/explore/widgets/popular_styles_card.dart';
import 'package:snip_fair/features/explore/widgets/default_stylist_card.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
// ignore_for_file: unawaited_futures

@RoutePage()
class ExploreMainScreen extends StatelessWidget implements AutoRouteWrapper {
  const ExploreMainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white10,
      body: RefreshIndicator(
        // Awaited, so the refresh indicator stays until every request ends.
        onRefresh: () => context.read<ExploreCubit>().loadAll(),
        child: SingleChildScrollView(
          child: Column(
            children: [
              //Search Bar
              12.verticalSpace,
              GestureDetector(
                onTap: () {
                  AutoTabsRouter.of(context).setActiveIndex(1);
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: AppColors.grey1,
                  ),
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Iconsax.search_normal),
                      10.horizontalSpace,
                      const AppText(text: 'Search for stylists'),
                    ],
                  ),
                ),
              ),
              24.verticalSpace,
              // Loading / error / empty explanation: never a blank page.
              const _ExplorePageStatusView(),
              //Most popular
              BlocBuilder<ExploreCubit, ExploreState>(
                buildWhen: (previous, current) =>
                    previous.trendingServices != current.trendingServices,
                builder: (context, state) {
                  return buildMostPopularStyles(
                    label: 'Trending styles',
                    portfolios: state.trendingServices.data ?? [],
                    isLoading: state.trendingServices.isLoading,
                  );
                },
              ),
              20.verticalSpace,
              //Top rated
              BlocBuilder<ExploreCubit, ExploreState>(
                buildWhen: (previous, current) =>
                    previous.topRated != current.topRated,
                builder: (context, state) {
                  return buildHorizontalStylists(
                    label: 'Top rated',
                    sellers: state.topRated.data?.data ?? [],
                    isLoading: state.topRated.isLoading,
                  );
                },
              ),
              12.verticalSpace,
              BlocBuilder<ExploreCubit, ExploreState>(
                buildWhen: (previous, current) =>
                    previous.nearByStylists != current.nearByStylists,
                builder: (context, state) {
                  return buildVerticalStylists(
                    label: 'NearBy',
                    sellers: state.nearByStylists.data?.data ?? [],
                    isLoading: state.nearByStylists.isLoading,
                  );
                },
              ),
              12.verticalSpace,
              BlocBuilder<ExploreCubit, ExploreState>(
                buildWhen: (previous, current) =>
                    previous.mostPopular != current.mostPopular,
                builder: (context, state) {
                  return buildHorizontalStylists(
                    label: 'Most popular',
                    sellers: state.mostPopular.data?.data ?? [],
                    isLoading: state.mostPopular.isLoading,
                  );
                },
              ),
              12.verticalSpace,
              BlocBuilder<ExploreCubit, ExploreState>(
                buildWhen: (previous, current) =>
                    previous.experiencedStylists != current.experiencedStylists,
                builder: (context, state) {
                  return buildVerticalStylists(
                    label: 'Experienced Stylists',
                    sellers: state.experiencedStylists.data?.data ?? [],
                    isLoading: state.experiencedStylists.isLoading,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildVerticalStylists({
    required String label,
    required List<SellerDetails> sellers,
    required bool isLoading,
  }) {
    if (sellers.isEmpty) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppText(
            text: label,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        8.verticalSpace,
        ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemBuilder: (context, index) {
            final seller = sellers[index];
            return DefaultStylistCard(
              seller: seller,
              onLikePressed: () {
                return context
                    .read<ExploreCubit>()
                    .likeStylist(seller.stylistProfile!.id!.toString());
              },
            );
          },
          separatorBuilder: (context, index) => 12.verticalSpace,
          itemCount: sellers.length,
        ),
      ],
    );
  }

  Widget buildHorizontalStylists({
    required String label,
    required List<SellerDetails> sellers,
    required bool isLoading,
  }) {
    if (isLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Shimmer.fromColors(
            baseColor: Colors.grey[300]!,
            highlightColor: Colors.grey[100]!,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: 150.w,
                height: 18.h,
                color: Colors.white, // This will be the "shimmered" area
              ),
            ),
          ),
          8.verticalSpace,
          SizedBox(
            height: 200,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemBuilder: (context, index) {
                return Shimmer.fromColors(
                  baseColor: Colors.grey[300]!,
                  highlightColor: Colors.grey[100]!,
                  child: Container(
                    width: 300.w,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        Stack(
                          children: [
                            Container(
                              width: double.infinity,
                              height: 150.h,
                              color: Colors
                                  .white, // This will be the "shimmered" area
                            ),
                            Positioned(
                              right: 12,
                              top: 12,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xffF9F6F5),
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                child: Container(
                                  width: 150.w,
                                  height: 12.h,
                                  color: Colors
                                      .white, // This will be the "shimmered" area
                                ),
                              ),
                            ),
                          ],
                        ),
                        8.verticalSpace,
                        Row(
                          children: [
                            8.horizontalSpace,
                            Container(
                              width: 50.w,
                              height: 15.h,
                              color: Colors
                                  .white, // This will be the "shimmered" area
                            ),
                            const Spacer(),
                            Container(
                              width: 120.w,
                              height: 30.h,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              // This will be the "shimmered" area
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
              separatorBuilder: (context, index) => 12.horizontalSpace,
              itemCount: 5,
            ),
          ),
        ],
      );
    }
    if (sellers.isEmpty) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              if (label == 'Top rated') ...[
                SvgPicture.asset(
                  Assets.images.crown,
                  colorFilter: const ColorFilter.mode(
                    Color(0xffE8AF09),
                    BlendMode.srcIn,
                  ),
                ),
                8.horizontalSpace,
              ],
              // Shrinks (with an ellipsis) instead of overflowing on narrow
              // screens or with large accessibility text.
              Flexible(
                child: AppText(
                  text: label,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              12.horizontalSpace,
              if (label == 'Top rated')
                Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xffE8AC09),
                        Color(0xffF87715),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  child: const AppText(
                    text: 'Elite Professionals',
                    fontSize: 10,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        ),
        8.verticalSpace,
        SizedBox(
          height: 250.h,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemBuilder: (context, index) {
              final seller = sellers[index];
              return TopStylistCard(
                seller: seller,
                onLikePressed: () {
                  return context
                      .read<ExploreCubit>()
                      .likeStylist(seller.stylistProfile!.id!.toString());
                },
              );
            },
            separatorBuilder: (context, index) => 12.horizontalSpace,
            itemCount: sellers.length,
          ),
        ),
      ],
    );
  }

  Widget buildMostPopularStyles({
    required String label,
    required List<SellerPortfolio> portfolios,
    required bool isLoading,
  }) {
    if (isLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Shimmer.fromColors(
            baseColor: Colors.grey[300]!,
            highlightColor: Colors.grey[100]!,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: 150.w,
                height: 18.h,
                color: Colors.white, // This will be the "shimmered" area
              ),
            ),
          ),
          8.verticalSpace,
          SizedBox(
            height: 230.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemBuilder: (context, index) {
                return Shimmer.fromColors(
                  baseColor: Colors.grey[300]!,
                  highlightColor: Colors.grey[100]!,
                  child: Container(
                    width: 300.w,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        Stack(
                          children: [
                            Container(
                              width: double.infinity,
                              height: 150.h,
                              color: Colors
                                  .white, // This will be the "shimmered" area
                            ),
                            Positioned(
                              right: 12,
                              top: 12,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xffF9F6F5),
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                child: Container(
                                  width: 150.w,
                                  height: 12,
                                  color: Colors
                                      .white, // This will be the "shimmered" area
                                ),
                              ),
                            ),
                          ],
                        ),
                        8.verticalSpace,
                        Row(
                          children: [
                            8.horizontalSpace,
                            Container(
                              width: 50.w,
                              height: 15.h,
                              color: Colors
                                  .white, // This will be the "shimmered" area
                            ),
                            const Spacer(),
                            Container(
                              width: 120.w,
                              height: 30.h,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              // This will be the "shimmered" area
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
              separatorBuilder: (context, index) => 12.horizontalSpace,
              itemCount: 5,
            ),
          ),
        ],
      );
    }

    if (portfolios.isEmpty) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              AppText(
                text: label,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ],
          ),
        ),
        8.verticalSpace,
        SizedBox(
          height: 230.h,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemBuilder: (context, index) {
              final portfolio = portfolios[index];
              return PopularStyleCard(
                portfolio: portfolio,
                onLikePressed: () {
                  return context
                      .read<ExploreCubit>()
                      .likePortfolio(portfolio.id!.toString());
                },
              );
            },
            separatorBuilder: (context, index) => 12.horizontalSpace,
            itemCount: portfolios.length,
          ),
        ),
      ],
    );
  }

  @override
  Widget wrappedRoute(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ExploreCubit>()..loadAll(),
      child: this,
    );
  }
}

/// Explains the page when it has nothing (or not everything) to show:
/// loading, a failed load (with the reason and a retry), or genuinely no
/// stylists. Results themselves are rendered by the sections.
class _ExplorePageStatusView extends StatelessWidget {
  const _ExplorePageStatusView();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ExploreCubit, ExploreState>(
      builder: (context, state) {
        switch (state.pageStatus) {
          case ExplorePageStatus.content:
            return const SizedBox.shrink();
          case ExplorePageStatus.loading:
            return Padding(
              key: const Key('explore_loading'),
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  const CircularProgressIndicator(
                    color: AppColors.primaryColor,
                  ),
                  12.verticalSpace,
                  const AppText(text: 'Finding stylists…'),
                ],
              ),
            );
          case ExplorePageStatus.partialError:
            return Padding(
              key: const Key('explore_partial_error'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: AppText(
                text: 'Some sections could not be loaded. '
                    'Pull down to refresh.',
                fontSize: 12,
                color: AppColors.grey3,
                letterSpacing: 0,
              ),
            );
          case ExplorePageStatus.error:
            return _message(
              key: const Key('explore_error'),
              icon: Iconsax.warning_2,
              title: "We couldn't load stylists",
              body: DomainError.from(
                state.firstError,
                fallback: 'Check your connection and try again.',
              ).message,
              action: TextButton(
                key: const Key('explore_retry'),
                onPressed: () => context.read<ExploreCubit>().loadAll(),
                child: const Text('Try again'),
              ),
            );
          case ExplorePageStatus.empty:
            return _message(
              key: const Key('explore_empty'),
              icon: Iconsax.search_status,
              title: 'No stylists available right now',
              body: 'Approved stylists appear here when they are taking '
                  'bookings. Pull down to refresh.',
            );
        }
      },
    );
  }

  Widget _message({
    required Key key,
    required IconData icon,
    required String title,
    required String body,
    Widget? action,
  }) {
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        children: [
          Icon(icon, size: 40, color: AppColors.grey3),
          12.verticalSpace,
          AppText(
            text: title,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
          6.verticalSpace,
          AppText(
            text: body,
            textAlign: TextAlign.center,
            color: AppColors.grey3,
            letterSpacing: 0,
          ),
          if (action != null) ...[8.verticalSpace, action],
        ],
      ),
    );
  }
}
