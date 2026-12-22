import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/initiator.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/recipient.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/features/customer_reviews/customer_review_actions.dart';

/// The other person in a conversation, as the chat payload describes them.
class ChatParticipant {
  const ChatParticipant({
    this.id,
    this.name,
    this.firstName,
    this.lastName,
    this.avatar,
    this.role,
  });

  /// Whichever of [recipient] / [initiator] is not [currentUserId].
  static ChatParticipant? other({
    required String? currentUserId,
    Recipient? recipient,
    Initiator? initiator,
  }) {
    if (recipient?.id != null && recipient!.id.toString() != currentUserId) {
      return ChatParticipant(
        id: recipient.id.toString(),
        name: recipient.name,
        firstName: recipient.firstName,
        lastName: recipient.lastName,
        avatar: recipient.avatar,
        role: recipient.role,
      );
    }
    if (initiator?.id != null && initiator!.id.toString() != currentUserId) {
      return ChatParticipant(
        id: initiator.id.toString(),
        name: initiator.name,
        firstName: initiator.firstName,
        lastName: initiator.lastName,
        avatar: initiator.avatar?.toString(),
        role: initiator.role,
      );
    }
    return null;
  }

  final String? id;
  final String? name;
  final String? firstName;
  final String? lastName;
  final String? avatar;
  final String? role;

  String get displayName => name ?? 'Unknown';

  String get initials {
    final first = firstName?.trim() ?? '';
    final last = lastName?.trim() ?? '';
    if (first.isNotEmpty || last.isNotEmpty) {
      return AppHelper.initialsFromName(first, last).toUpperCase();
    }
    final parts =
        (name ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    return AppHelper.initialsFromName(
      parts.first,
      parts.length > 1 ? parts.last : '',
    ).toUpperCase();
  }

  /// The customer id whose profile a STYLIST may try to open from this chat,
  /// or null (customer viewers, chats with non-customers). Only decides
  /// whether to show the link: the profile is still authorized by the
  /// backend through one of the stylist's bookings with this customer.
  String? customerIdForStylist({required bool viewerIsStylist}) =>
      viewerIsStylist && role == 'customer' ? id : null;
}

/// Opens [customerId]'s profile from a chat (shared by the chat header and
/// the Chats list).
void openChatCustomerProfile(BuildContext context, String customerId) {
  CustomerReviewActions.openCustomerProfileFromChat(
    context,
    customerId: customerId,
  );
}

/// The customer's photo, or their initials when there is none.
class ChatCustomerAvatar extends StatelessWidget {
  const ChatCustomerAvatar({
    required this.participant,
    this.radius = 16,
    super.key,
  });

  final ChatParticipant participant;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final avatar = participant.avatar;
    final hasPhoto = avatar != null && avatar.isNotEmpty;
    return CircleAvatar(
      key: const Key('chat-customer-avatar'),
      radius: radius,
      backgroundColor: AppColors.grey1,
      backgroundImage: hasPhoto
          ? CachedNetworkImageProvider(avatar.completeImagePath())
          : null,
      child: hasPhoto
          ? null
          : AppText(
              key: const Key('chat-customer-initials'),
              text: participant.initials,
              color: AppColors.grey3,
              fontSize: radius * 0.8,
              fontWeight: FontWeight.w600,
            ),
    );
  }
}

/// Chat header title for a stylist talking to a customer: photo/initials and
/// name, one tap target that opens the customer's profile.
class ChatCustomerHeader extends StatelessWidget {
  const ChatCustomerHeader({
    required this.participant,
    required this.onOpenProfile,
    super.key,
  });

  final ChatParticipant participant;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: "View ${participant.displayName}'s profile",
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('chat-header-customer'),
          borderRadius: BorderRadius.circular(24),
          onTap: onOpenProfile,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChatCustomerAvatar(participant: participant),
                  const SizedBox(width: 8),
                  Flexible(
                    child: AppText(
                      key: const Key('chat-header-customer-name'),
                      text: participant.displayName,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryColor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
