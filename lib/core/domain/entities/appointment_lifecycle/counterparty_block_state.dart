/// `counterparty_block_state` on the appointment payload: the signed-in
/// participant's block relation to the other participant. The backend
/// decides it; the app never guesses from a failed send.
enum CounterpartyBlockState {
  /// Neither has blocked the other: messaging as usual.
  none,

  /// The signed-in user blocked the other participant (and may unblock).
  blockedByMe,

  /// The other participant blocked the signed-in user (only they can undo it).
  blockedByThem,

  /// Not sent (an older backend): no messaging action is offered.
  unknown;

  static CounterpartyBlockState parse(Object? raw) => switch (raw) {
        'none' => none,
        'blocked_by_me' => blockedByMe,
        'blocked_by_them' => blockedByThem,
        _ => unknown,
      };
}
