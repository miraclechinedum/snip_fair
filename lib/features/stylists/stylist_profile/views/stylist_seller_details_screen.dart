import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:flutter_svg/svg.dart';
import 'package:iconsax/iconsax.dart';
import 'package:flutter/material.dart';
import 'package:auto_route/auto_route.dart';
import 'package:snip_fair/gen/assets.gen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/theme/theme.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/social_links_view.dart';
import 'package:snip_fair/core/utils/social_links.dart';
import 'package:snip_fair/features/explore/widgets/popular_styles_card.dart';
import 'package:snip_fair/features/explore/widgets/default_stylist_card.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/features/stylists/stylist_profile/cubit/stylist_seller_details_cubit.dart';
import 'package:snip_fair/features/stylists/stylist_profile/stylist_profile_display.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/custom_button.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/features/safety/widgets/safety_user_actions.dart';

@RoutePage()
class StylistSellerDetailsScreen extends StatelessWidget implements AutoRouteWrapper {
  const StylistSellerDetailsScreen({super.key, this.seller, this.id});
  final String? id;
  final SellerDetails? seller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        body: BlocBuilder<StylistSellerDetailsCubit, StylistSellerDetailsState>(
          builder: (context, state) {
            final details = state.sellerDetails;
            // Not loaded yet: a spinner, never an empty profile.
            if (details.isIdle || details.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (!details.hasSuccess) {
              return StylistProfileUnavailableView(error: details.error);
            }
            final sections = StylistProfileSections.of(details.data);
            final tabs = sections.map((section) => section.title).toList();
            return DefaultTabController(
              key: ValueKey(tabs.join('|')),
              length: tabs.length,
              child: NestedScrollView(
                headerSliverBuilder: (context, innerBoxIsScrolled) {
                  return [_buildAppBar(context, innerBoxIsScrolled, tabs)];
                },
                body: TabBarView(
                  children: List.generate(tabs.length, (index) {
                    return SafeArea(
                      top: false,
                      child: Builder(
                        builder: (BuildContext context) {
                          return sections[index].view;
                        },
                      ),
                    );
                  }),
                ),
              ),
            );
          },
        ),
    );
  }

  SliverOverlapAbsorber _buildAppBar(
    BuildContext context,
    bool innerBoxIsScrolled,
    List<String> tabs,
  ) {
    return SliverOverlapAbsorber(
      handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
      sliver: SliverAppBar(
        foregroundColor: Colors.white,
        backgroundColor: AppColors.primaryColor,
        expandedHeight: 500.h,
        forceElevated: innerBoxIsScrolled,
        pinned: true,
        actions: const [_StylistSafetyMenu()],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kTextTabBarHeight),
          child: ColoredBox(
            color: Colors.white,
            child: TabBar(
              // These are the widgets to put in each tab in the tab bar.
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              padding: EdgeInsets.zero,
              tabs: tabs.map((String name) => Tab(text: name)).toList(),
              indicatorColor: AppColors.primaryColor,
              labelColor: AppColors.primaryColor,
              labelStyle: AppTextStyle.body2.copyWith(fontWeight: FontWeight.w600),
              unselectedLabelStyle: AppTextStyle.body2,
            ),
          ),
        ),
        flexibleSpace: FlexibleSpaceBar(
          stretchModes: const <StretchMode>[
            StretchMode.zoomBackground,
            StretchMode.blurBackground,
          ],
          background: Stack(
            children: [
              SizedBox.expand(
                child: Container(
                  padding: EdgeInsets.only(top: 50.h),
                  height: 30.h,
                  color: Colors.white,
                ),
              ),
              BlocBuilder<StylistSellerDetailsCubit, StylistSellerDetailsState>(
                builder: (context, state) {
                  return Container(
                    height: 150.h,
                    decoration: const BoxDecoration(
                      gradient: AppColors.appgradient,
                    ),
                    child: GestureDetector(
                      onTap: () {
                        if (state.sellerDetails.data?.stylistProfile?.banner.completeImagePath() ==
                            null) {
                          return;
                        }
                        AppHelper.showImagePreview(
                          context,
                          imageUrl:
                              state.sellerDetails.data!.stylistProfile!.banner!.completeImagePath(),
                        );
                      },
                      child: CachedNetworkImage(
                        imageUrl:
                            state.sellerDetails.data?.stylistProfile?.banner?.completeImagePath() ??
                                '',
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: 150.h,
                        errorWidget: (context, url, error) {
                          return ColoredBox(
                            color: Colors.grey.shade200,
                            child: Center(
                              child: SvgPicture.asset(Assets.images.logo),
                            ),
                          );
                        },
                        placeholder: (context, url) => const LinearProgressIndicator(),
                      ),
                    ),
                  );
                },
              ),
              BlocBuilder<StylistSellerDetailsCubit, StylistSellerDetailsState>(
                builder: (context, state) {
                  final seller = state.sellerDetails.data ?? SellerDetails();
                  return Container(
                    height: 190.h,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          GestureDetector(
                            onTap: () {
                              if (state.sellerDetails.data?.avatar.completeImagePath() == null) {
                                return;
                              }
                              AppHelper.showImagePreview(
                                context,
                                imageUrl: state.sellerDetails.data!.avatar!.completeImagePath(),
                              );
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 500),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white,
                                  width: 5,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: CircleAvatar(
                                radius: 30.r,
                                backgroundImage: state.sellerDetails.data?.avatar != null
                                    ? CachedNetworkImageProvider(
                                        state.sellerDetails.data!.avatar!.completeImagePath(),
                                      )
                                    : null,
                                child: state.sellerDetails.data?.avatar != null
                                    ? null
                                    : AppText(
                                        text: StylistProfileDisplay.initials(seller),
                                        color: AppColors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w600,
                                      ),
                              ),
                            ),
                          ),
                          if (!StylistProfileDisplay.isHistorical(seller))
                          LikeItemWidget(
                            onLikePressed: () async {
                              final profileId = state.sellerDetails.data?.stylistProfile?.id;
                              if (profileId == null) return false;
                              return context
                                  .read<StylistSellerDetailsCubit>()
                                  .likeStylist(profileId.toString());
                            },
                            isLiked: state.sellerDetails.data?.favourite ?? false,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              BlocBuilder<StylistSellerDetailsCubit, StylistSellerDetailsState>(
                builder: (context, state) {
                  final seller = state.sellerDetails.data ?? SellerDetails();
                  final historical = StylistProfileDisplay.isHistorical(seller);
                  return Container(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16.w,
                        vertical: 50.h,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          12.verticalSpace,
                          Row(
                            children: [
                              AppText(
                                text: StylistProfileDisplay.name(seller),
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                              10.horizontalSpace,
                              // Identity verification is the backend's
                              // identity_verified, not the account status.
                              VerifiedBadge(
                                verified: state.sellerDetails.data?.identityVerified,
                                size: 22,
                              ),
                            ],
                          ),
                          AppText(
                            text: state.sellerDetails.data?.stylistProfile?.businessName ?? '',
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryColor,
                          ),
                          5.verticalSpace,
                          if (historical) ...[
                            const HistoricalProfileBadge(),
                            if (StylistProfileDisplay.historicalExperience(
                              seller,
                            ) case final experience?) ...[
                              6.verticalSpace,
                              AppText(
                                text: experience,
                                fontSize: 12,
                                color: AppColors.grey3,
                              ),
                            ],
                          ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Icon(
                                Iconsax.star1,
                                color: Colors.amber,
                                size: 20,
                              ),
                              5.horizontalSpace,
                              AppText(
                                text: state.sellerDetails.data?.averageRating?.toString() ?? '0',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              5.horizontalSpace,
                              AppText(
                                text: '(${state.sellerDetails.data?.reviewsCount ?? 0} Reviews)',
                                fontSize: 12,
                                color: AppColors.grey3,
                              ),
                            ],
                          ),
                          3.verticalSpace,
                          if (StylistProfileDisplay.location(seller)
                              case final location?)
                            Row(
                              children: [
                                const Icon(
                                  Iconsax.location,
                                  size: 15,
                                  color: AppColors.grey3,
                                ),
                                4.horizontalSpace,
                                Expanded(
                                  child: AppText(
                                    text: location,
                                    fontSize: 10,
                                    color: AppColors.grey3,
                                  ),
                                ),
                              ],
                            ),
                          if (historical) ...[
                            12.verticalSpace,
                            const NoLongerBookableNotice(),
                          ] else ...[
                          Divider(color: Colors.grey.shade200),
                          SizedBox(
                            height: 80.h,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    children: [
                                      AppText(
                                        text: StylistProfileDisplay.servicesCompleted(seller),
                                        fontSize: 20,
                                        maxLines: 1,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primaryColor,
                                      ),
                                      const AppText(
                                        text: 'Services \nCompleted',
                                        textAlign: TextAlign.center,
                                        fontSize: 10,
                                        color: AppColors.blackShade1,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ],
                                  ),
                                ),
                                VerticalDivider(color: Colors.grey.shade200),
                                Expanded(
                                  child: Column(
                                    children: [
                                      AppText(
                                        text: StylistProfileDisplay.experience(seller),
                                        fontSize: 20,
                                        maxLines: 1,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primaryColor,
                                      ),
                                      const AppText(
                                        text: 'Work \nExperience',
                                        textAlign: TextAlign.center,
                                        fontSize: 10,
                                        color: AppColors.blackShade1,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ],
                                  ),
                                ),
                                VerticalDivider(color: Colors.grey.shade200),
                                Expanded(
                                  child: Column(
                                    children: [
                                      AppText(
                                        text: StylistProfileDisplay.responseTime(seller),
                                        fontSize: 20,
                                        maxLines: 1,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primaryColor,
                                      ),
                                      const AppText(
                                        text: 'Max Response \nTime',
                                        textAlign: TextAlign.center,
                                        fontSize: 10,
                                        color: AppColors.blackShade1,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          12.verticalSpace,
                          Column(
                            children: [
                              Container(
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  border: Border.all(color: AppColors.grey1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    children: [
                                      AppText(
                                        text: StylistProfileDisplay.priceRange(seller),
                                        fontSize: 16,
                                        color: AppColors.primaryColor,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      const AppText(
                                        text: 'Price range',
                                        fontSize: 12,
                                      ),
                                      5.verticalSpace,
                                      AppText(
                                        text: StylistProfileDisplay.nextAvailable(seller) ?? '',
                                        color: Colors.green,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget wrappedRoute(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<StylistSellerDetailsCubit>()..init(seller: seller, id: id),
      child: this,
    );
  }
}

class AboutView extends StatelessWidget {
  const AboutView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<StylistSellerDetailsCubit>().state;
    if (state.sellePortfolio.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final historical =
        StylistProfileDisplay.isHistorical(state.sellerDetails.data);

    return CustomScrollView(
      key: const PageStorageKey<String>('about'),
      slivers: <Widget>[
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white,
                    border: Border.all(color: AppColors.grey1),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        text: 'About ${state.sellerDetails.data?.firstName ?? 'N/A'}',
                        fontWeight: FontWeight.w600,
                      ),
                      8.verticalSpace,
                      AppText(
                        text: state.sellerDetails.data?.bio ?? 'No about available',
                        fontSize: 14,
                        color: AppColors.blackShade1,
                      ),
                      // Social profiles from `user.stylist_profile.socials`;
                      // nothing is shown when there are no valid links.
                      Builder(
                        builder: (context) {
                          final links = SocialLinks.displayable(
                            (state.sellerDetails.data?.stylistProfile?.socials ??
                                    const [])
                                .map(
                              (s) => (platform: s.socialApp, url: s.url),
                            ),
                          );
                          if (links.isEmpty) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: SocialLinksView(
                              title: 'Social media',
                              links: links,
                            ),
                          );
                        },
                      ),
                      if (!historical) ...[
                      12.verticalSpace,
                      const AppText(
                        text: 'Specialties',
                        fontWeight: FontWeight.w600,
                      ),
                      8.verticalSpace,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: state.sellerDetails.data?.categories
                                ?.map(
                                  (tag) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryColor.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: AppText(
                                      text: tag.name ?? 'N/A',
                                      fontSize: 12,
                                      color: AppColors.primaryColor,
                                    ),
                                  ),
                                )
                                .toList() ??
                            [],
                      ),
                      12.verticalSpace,
                      const AppText(
                        text: 'Education & Certifications',
                        fontWeight: FontWeight.w600,
                      ),
                      8.verticalSpace,
                      AppText(
                        text: state.sellerDetails.data?.stylistCertifications
                                ?.map((cert) => cert ?? 'N/A')
                                .join(', ') ??
                            'No education or certifications available',
                        color: AppColors.blackShade1,
                      ),
                      ],
                    ],
                  ),
                ),
                if (!historical) ...[
                12.verticalSpace,
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white,
                    border: Border.all(color: AppColors.grey1),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppText(
                        text: 'Working Hours & Availability',
                        fontWeight: FontWeight.w600,
                      ),
                      8.verticalSpace,
                      const Divider(),
                      ...List.generate(
                        state.sellerDetails.data?.workingHours?.length ?? 0,
                        (index) {
                          final workingHour = state.sellerDetails.data?.workingHours?[index];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                AppText(
                                  text: workingHour?.day.capitalizeFirstLetter() ?? 'N/A',
                                  fontSize: 14,
                                  color: AppColors.black,
                                  fontWeight: FontWeight.w600,
                                ),
                                const Spacer(),
                                AppText(
                                  text: workingHour?.slots?.isEmpty ?? false
                                      ? 'Closed'
                                      : AppHelper.fromStartToEndTimeFromSlots(
                                          context,
                                          workingHour?.slots ?? [],
                                        ),
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.blackShade1,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                ],
                12.verticalSpace,
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white,
                    border: Border.all(color: AppColors.grey1),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppText(
                        text: 'Customer Care',
                        fontWeight: FontWeight.w600,
                      ),
                      8.verticalSpace,
                      Row(
                        children: [
                          const Icon(
                            Icons.mail_outline,
                            color: AppColors.grey3,
                            size: 18,
                          ),
                          5.horizontalSpace,
                          const AppText(text: 'support@snipfair.com'),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class ReviewsView extends StatelessWidget {
  const ReviewsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<StylistSellerDetailsCubit>().state;
    if (state.sellePortfolio.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final reviews = state.sellerDetails.data?.reviews ?? [];
    if (reviews.isEmpty) {
      return const Center(
        child: AppText(text: 'No reviews yet', color: AppColors.grey3),
      );
    }
    return CustomScrollView(
      key: const PageStorageKey<String>('services'),
      slivers: <Widget>[
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          sliver: SliverFixedExtentList(
            itemExtent: 100,
            delegate: SliverChildBuilderDelegate(
              (BuildContext context, int index) {
                final review = reviews[index];
                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white,
                    boxShadow: AppColors.defaultBoxShadow,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppText(
                              text: review.appointment?.customer?.name ?? 'N/A',
                              fontWeight: FontWeight.bold,
                            ),
                            Text.rich(
                              TextSpan(
                                children: [
                                  ...List.generate(
                                    int.tryParse(review.rating.toString()) ?? 0,
                                    (index) => const WidgetSpan(
                                      child: Icon(
                                        Iconsax.star1,
                                        color: Colors.amber,
                                        size: 15,
                                      ),
                                    ),
                                  ),
                                  TextSpan(
                                    text: ' ${review.createdAt?.toTimeAgo() ?? ''}',
                                    style: AppTextStyle.caption.copyWith(color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                            5.verticalSpace,
                            AppText(
                              text: review.comment ?? 'N/A',
                              fontSize: 12,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: const AppText(text: 'Customer', fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
              childCount: reviews.length,
            ),
          ),
        ),
      ],
    );
  }
}

class PortfolioView extends StatelessWidget {
  const PortfolioView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<StylistSellerDetailsCubit>().state;
    if (state.sellePortfolio.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return CustomScrollView(
      key: const PageStorageKey<String>('portfolio'),
      slivers: <Widget>[
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          sliver: SliverGrid(
            delegate: SliverChildListDelegate(
              List.generate(state.sellerDetails.data?.mediaUrls?.length ?? 0, (index) {
                return GestureDetector(
                  onTap: () {
                    if (state.sellerDetails.data?.mediaUrls?[index].completeImagePath() == null) {
                      return;
                    }
                    context.router.pushWidget(
                      FullScreenImageView(
                        imagePath: state.sellerDetails.data!.mediaUrls![index].completeImagePath(),
                      ),
                    );
                  },
                  child: CachedNetworkImage(
                    imageUrl: state.sellerDetails.data?.mediaUrls?[index].completeImagePath() ?? '',
                    fit: BoxFit.cover,
                    placeholder: (context, url) => Container(color: Colors.grey.shade200),
                    errorWidget: (context, url, error) {
                      return ColoredBox(
                        color: Colors.grey.shade200,
                        child: Center(child: SvgPicture.asset(Assets.images.logo)),
                      );
                    },
                  ),
                );
              }),
            ),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 5,
              crossAxisSpacing: 5,
            ),
          ),
        ),
      ],
    );
  }
}

class ServicesListView extends StatelessWidget {
  const ServicesListView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<StylistSellerDetailsCubit, StylistSellerDetailsState>(
      builder: (context, state) {
        if (state.sellePortfolio.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        final services = state.sellePortfolio.data?.data ?? [];
        return CustomScrollView(
          key: const PageStorageKey<String>('services'),
          slivers: <Widget>[
            SliverOverlapInjector(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              sliver: SliverList.separated(
                separatorBuilder: (context, index) => 10.verticalSpace,
                itemBuilder: (context, index) {
                  final service = services[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PopularStyleCard(
                      portfolio: service,
                      showFullDescription: true,
                    ),
                  );
                },
                itemCount: services.length,
              ),
            ),
          ],
        );
      },
    );
  }
}

class FullScreenImageView extends StatelessWidget {
  const FullScreenImageView({required this.imagePath, super.key});

  final String imagePath;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Center(
          child: InteractiveViewer(
            child: CachedNetworkImage(
              imageUrl: imagePath,
              placeholder: (context, url) => const CircularProgressIndicator(),
              errorWidget: (context, url, error) {
                return ColoredBox(
                  color: Colors.grey.shade200,
                  child: Center(child: SvgPicture.asset(Assets.images.logo)),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Report / Block for the stylist on this profile (signed-in users only,
/// never on one's own profile).
class _StylistSafetyMenu extends StatelessWidget {
  const _StylistSafetyMenu();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppCubit>().state;
    final seller = context.select(
      (StylistSellerDetailsCubit cubit) => cubit.state.sellerDetails.data,
    );
    final sellerId = seller?.id?.toString();
    if (app.status != AuthStatus.authenticated ||
        sellerId == null ||
        sellerId == app.user.id?.toString()) {
      return const SizedBox.shrink();
    }
    return SafetyUserMenu(
      userId: sellerId,
      userName: seller?.name,
      iconColor: Colors.white,
    );
  }
}

/// Shown instead of the profile when it could not be loaded. A stylist without
/// a public profile (404: no longer approved, inactive or closed account, or
/// blocked) gets a plain explanation; other errors offer Retry.
class StylistProfileUnavailableView extends StatelessWidget {
  const StylistProfileUnavailableView({super.key, this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    final unavailable =
        StylistSellerDetailsCubit.isProfileUnavailable(error);
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BackButton(),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Iconsax.user_remove,
                      size: 48,
                      color: AppColors.grey3,
                    ),
                    16.verticalSpace,
                    AppText(
                      text: unavailable
                          ? 'Profile not available'
                          : "Couldn't load this profile",
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      textAlign: TextAlign.center,
                    ),
                    8.verticalSpace,
                    AppText(
                      text: unavailable
                          ? "This stylist's profile isn't available right now. "
                              'Your appointments with them are not affected.'
                          : DomainError.from(
                              error,
                              fallback: 'Please check your connection and '
                                  'try again.',
                            ).message,
                      color: AppColors.grey3,
                      textAlign: TextAlign.center,
                    ),
                    if (!unavailable) ...[
                      24.verticalSpace,
                      CustomButton(
                        title: 'Retry',
                        onPressed: () => context
                            .read<StylistSellerDetailsCubit>()
                            .retry(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One tab of the stylist profile.
typedef StylistProfileSection = ({String title, Widget view});

/// The profile's tabs, from the backend's explicit flags only (never inferred
/// from missing fields). An ordinary public profile keeps all four, in order.
/// A historical profile (`profile_access: historical`) shows About only: it has
/// no services, prices, portfolio or reviews, and no booking can start from it.
/// `bookable: false` on its own hides Services & Pricing, where booking
/// starts.
abstract final class StylistProfileSections {
  static const about = 'About';
  static const services = 'Services & Pricing';
  static const portfolio = 'Portfolio & Work Samples';
  static const reviews = 'Reviews';

  static List<StylistProfileSection> of(SellerDetails? seller) {
    final historical = StylistProfileDisplay.isHistorical(seller);
    return [
      (title: about, view: const AboutView()),
      if (StylistProfileDisplay.canBook(seller))
        (title: services, view: const ServicesListView()),
      if (!historical) ...[
        (title: portfolio, view: const PortfolioView()),
        (title: reviews, view: const ReviewsView()),
      ],
    ];
  }
}

/// The subtle "Historical profile" marker.
class HistoricalProfileBadge extends StatelessWidget {
  const HistoricalProfileBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.grey1,
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Iconsax.clock, size: 14, color: AppColors.grey3),
          SizedBox(width: 4),
          AppText(
            text: StylistProfileDisplay.historicalLabel,
            fontSize: 12,
            color: AppColors.grey3,
            fontWeight: FontWeight.w600,
          ),
        ],
      ),
    );
  }
}

/// The notice that replaces stats, prices and availability on a historical
/// profile.
class NoLongerBookableNotice extends StatelessWidget {
  const NoLongerBookableNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.grey1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        children: [
          Icon(Iconsax.info_circle, size: 18, color: AppColors.grey3),
          SizedBox(width: 8),
          Expanded(
            child: AppText(
              text: StylistProfileDisplay.noLongerBookableNotice,
              color: AppColors.blackShade1,
            ),
          ),
        ],
      ),
    );
  }
}
