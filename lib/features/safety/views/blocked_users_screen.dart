import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';
import 'package:snip_fair/features/safety/widgets/safety_user_actions.dart';

String _avatarUrl(String avatar) =>
    avatar.startsWith('http') ? avatar : avatar.completeImagePath();

/// Account › Blocked users (`GET/DELETE /blocks`).
class BlockedUsersScreen extends StatelessWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => BlockedUsersCubit(SafetyDeps.blockedUsers)..load(),
      child: Scaffold(
        appBar: AppBar(title: const Text('Blocked users')),
        body: BlocBuilder<BlockedUsersCubit, ProcessState<List<BlockedUser>>>(
          builder: (context, state) {
            final cubit = context.read<BlockedUsersCubit>();
            final users = state.data;
            if (users == null) {
              if (state.hasError) {
                return ListLoadError(
                  error: state.error,
                  title: "Couldn't load blocked users",
                  onRetry: cubit.load,
                );
              }
              return const Center(child: CircularProgressIndicator());
            }
            return RefreshIndicator(
              onRefresh: cubit.load,
              child: users.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: const [
                        Text(
                          "You haven't blocked anyone. You can block someone "
                          'from their profile, a chat or an appointment.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : ListView(
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Text(
                            'Blocked users cannot book with you or message '
                            'you, and you cannot book with or message them. '
                            'Existing bookings are not cancelled.',
                            style: TextStyle(color: AppColors.grey3),
                          ),
                        ),
                        for (final user in users)
                          ListTile(
                            key: ValueKey('blocked-user-${user.userId}'),
                            leading: CircleAvatar(
                              backgroundColor: AppColors.grey5,
                              backgroundImage: user.avatar == null
                                  ? null
                                  : CachedNetworkImageProvider(
                                      _avatarUrl(user.avatar!),
                                    ),
                              child: user.avatar == null
                                  ? const Icon(Icons.person)
                                  : null,
                            ),
                            title: Text(user.name ?? 'User'),
                            trailing: TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(
                                  kSafetyMinTapTarget,
                                  kSafetyMinTapTarget,
                                ),
                              ),
                              onPressed: () => confirmAndUnblockUser(
                                context,
                                userId: user.userId,
                                name: user.name,
                              ),
                              child: const Text('Unblock'),
                            ),
                          ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}
