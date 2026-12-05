import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/availability_schedule/availability_schedule.dart';
import 'package:snip_fair/core/domain/entities/payment_method/payment_method.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/features/account/seller/availability/cubit/seller_availability_schedule_cubit.dart';
import 'package:snip_fair/features/account/seller/payment_methods/cubit/seller_payment_methods_cubit.dart';
import 'package:snip_fair/features/account/shared/account_closure.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

/// Screen-scoped cubits are closed when the user leaves the screen. A
/// request still in flight must then finish quietly, not throw
/// "Cannot emit new states after calling close".
void main() {
  late _MockProfileRepository repo;

  setUp(() => repo = _MockProfileRepository());

  test('payment methods: closing mid-request does not emit after close',
      () async {
    final pending = Completer<ApiResult<List<PaymentMethod>>>();
    when(() => repo.getPaymentMethods()).thenAnswer((_) => pending.future);
    final cubit = SellerPaymentMethodsCubit(repo);

    final load = cubit.getPaymentMethods();
    await cubit.close();
    pending.complete(const ApiResult.success(data: []));

    await expectLater(load, completes);
  });

  test('availability: closing mid-request (failure path) does not throw',
      () async {
    final pending = Completer<ApiResult<AvailabilitySchedule>>();
    when(() => repo.getAvailability()).thenAnswer((_) => pending.future);
    final cubit = SellerAvailabilityScheduleCubit(repo);

    final load = cubit.getAvailabilitySchedule();
    await cubit.close();
    pending.complete(
      const ApiResult.failure(error: RemoteException.timeoutError()),
    );

    await expectLater(load, completes);
  });

  group('user-visible error text never shows internals', () {
    test('a generic "Server Error" body becomes the friendly fallback', () {
      final error = RemoteException.httpError(500);
      expect(
        AccountClosure.errorMessage(error),
        isNot(contains('Server Error')),
      );
      expect(
        DomainError.from(error, fallback: 'Upload failed').message,
        'Upload failed',
      );
    });

    test('a non-domain exception is never stringified', () {
      final error = StateError('Bad state: secret internals at line 42');
      expect(
        DomainError.from(error, fallback: 'Upload failed').message,
        'Upload failed',
      );
      expect(
        AccountClosure.errorMessage(error),
        isNot(contains('internals')),
      );
    });

    test("the server's own message is still shown", () {
      const error = RemoteException.serverError(
        422,
        ServerError(message: 'That time is no longer available.'),
      );
      expect(
        DomainError.from(error, fallback: 'x').message,
        'That time is no longer available.',
      );
      expect(ListLoadError.fallbackMessage, isNotEmpty);
    });
  });
}
