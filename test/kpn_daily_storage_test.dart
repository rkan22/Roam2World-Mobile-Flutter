import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_quote.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_storage.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_pending_order.dart';

import 'movistar_intent_repository_test.dart' show TestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorage storage;
  late KpnDailyStorage repository;

  setUp(() {
    AuthState.instance.signedIn();

    storage = TestStorage();

    repository = KpnDailyStorage(storage: storage);
  });

  tearDown(() {
    AuthState.instance.signedOut();
  });

  KpnDailyQuote quote({
    int days = 7,
    int clientId = 219,
    String iccid = '89340481234567890123',
    bool expired = false,
  }) => KpnDailyQuote(
    input: KpnDailyQuoteInput(
      packageId: 'WM-EU-B-10GB-${days}D',
      iccid: iccid,
      clientId: clientId,
      reference: KpnDailyStorage.newReference(),
      paymentMethod: 'cash',
    ),
    amountUsd: '9.87',
    receivedAt: DateTime.now().toUtc().subtract(
      Duration(minutes: expired ? 3 : 0),
    ),
  );

  Future<KpnDailyPendingOrder> reserve({
    int days = 7,
    int clientId = 219,
    String iccid = '89340481234567890123',
    bool confirmed = true,
    bool expired = false,
  }) => repository.reserve(
    quote: quote(
      days: days,
      clientId: clientId,
      iccid: iccid,
      expired: expired,
    ),
    confirmed: confirmed,
  );

  test('confirmed order stored securely', () async {
    final pending = await reserve();

    expect(storage.references.length, 1);
    expect(pending.amountUsd, '9.87');
    expect(pending.input.clientId, 219);
  });

  test('pending order round trip', () async {
    final pending = await reserve();

    final restored = KpnDailyPendingOrder.decode(pending.encode());

    expect(restored.input.reference, pending.input.reference);

    expect(restored.input.iccid, pending.input.iccid);
  });

  test('same ICCID cannot purchase twice', () async {
    await reserve();

    await expectLater(reserve(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('different duration on same ICCID blocked', () async {
    await reserve(days: 7);

    await expectLater(reserve(days: 30), throwsStateError);
  });

  test('different customer on same ICCID blocked', () async {
    await reserve(clientId: 219);

    await expectLater(reserve(clientId: 220), throwsStateError);
  });

  test('different ICCID has independent reference', () async {
    await reserve();

    await reserve(iccid: '89340481234567890124');

    expect(storage.references.length, 2);
  });

  test('different account has independent reference', () async {
    await reserve();

    storage.userId = '44';

    await reserve();

    expect(storage.references.length, 2);
  });

  test('restart preserves original reference', () async {
    final pending = await reserve();

    repository = KpnDailyStorage(storage: storage);

    final recovered = await repository.read(pending.input.iccid);

    expect(recovered?.input.reference, pending.input.reference);

    await expectLater(reserve(), throwsStateError);
  });

  test('unconfirmed order not stored', () async {
    await expectLater(reserve(confirmed: false), throwsStateError);

    expect(storage.references, isEmpty);
  });

  test('expired quote not stored', () async {
    await expectLater(reserve(expired: true), throwsStateError);

    expect(storage.references, isEmpty);
  });

  test('client role cannot reserve', () async {
    storage.role = 'client';

    await expectLater(reserve(), throwsStateError);

    expect(storage.references, isEmpty);
  });

  test('signed out session cannot reserve', () async {
    AuthState.instance.signedOut();

    await expectLater(reserve(), throwsStateError);
  });

  test('corrupt pending record rejected', () {
    expect(() => KpnDailyPendingOrder.decode('{}'), throwsStateError);
  });

  test('generated references are distinct', () {
    final references = List.generate(
      100,
      (_) => KpnDailyStorage.newReference(),
    );

    expect(references.toSet().length, 100);
  });

  test('simultaneous reservation allows one winner', () async {
    Future<bool> attempt() async {
      try {
        await reserve();
        return true;
      } on StateError {
        return false;
      }
    }

    final results = await Future.wait([attempt(), attempt()]);

    expect(results.where((value) => value).length, 1);

    expect(storage.references.length, 1);
  });
}
