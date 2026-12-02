import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/llamaya/llamaya_usage.dart';

const gb = 1024 * 1024 * 1024;
final now = DateTime.utc(2026, 12, 2);

Map<String, dynamic> bonus({
  String id = 'BONUS-001',
  int total = 25 * gb,
  int used = 5 * gb,
  int remaining = 20 * gb,
  String expiry = '2026-12-25T00:00:00Z',
  String activation = '2026-11-28T00:00:00Z',
}) => {
  'id': id,
  'catalogueId': 'PO_Travel_15',
  'activationDate': activation,
  'expirationDate': expiry,
  'consumptionSummary': [
    {
      'consumptionType': 'DATA',
      'unit': 'BYTE',
      'totalAmount': total,
      'consumedAmount': used,
      'remainingAmount': remaining,
    },
  ],
};

Map<String, dynamic> payload({
  bool simulated = false,
  String source = 'masorange_readonly',
  String phone = '+34600000000',
  String status = 'active',
  List<Map<String, dynamic>>? bonuses,
}) => {
  'data': {
    'simulated': simulated,
    'dataSource': source,
    'msisdn': phone,
    'lineStatus': status,
    'bonuses': bonuses ?? [bonus()],
  },
};

LlamayaUsage parse(dynamic data) =>
    LlamayaUsage.fromResponse(data, mobileNumber: '+34600000000', now: now);

void main() {
  test('verified 25GB package usage', () {
    final usage = parse(payload());

    expect(usage.totalGb, 25);
    expect(usage.usedGb, 5);
    expect(usage.remainingGb, 20);
    expect(usage.remainingRatio, 0.8);
    expect(usage.packageCount, 1);
  });

  test('two active packages are aggregated', () {
    final usage = parse(
      payload(
        bonuses: [
          bonus(),
          bonus(id: 'BONUS-002'),
        ],
      ),
    );

    expect(usage.totalGb, 50);
    expect(usage.usedGb, 10);
    expect(usage.remainingGb, 40);
    expect(usage.packageCount, 2);
  });

  test('expired packages are excluded', () {
    final usage = parse(
      payload(
        bonuses: [
          bonus(),
          bonus(id: 'BONUS-002', expiry: '2026-12-01T00:00:00Z'),
        ],
      ),
    );

    expect(usage.totalGb, 25);
    expect(usage.packageCount, 1);
  });

  test('future packages are excluded', () {
    final usage = parse(
      payload(
        bonuses: [
          bonus(),
          bonus(id: 'BONUS-002', activation: '2026-12-10T00:00:00Z'),
        ],
      ),
    );

    expect(usage.totalGb, 25);
  });

  test('simulated usage is rejected', () {
    expect(() => parse(payload(simulated: true)), throwsStateError);
  });

  test('unverified source is rejected', () {
    expect(() => parse(payload(source: 'unknown')), throwsStateError);
  });

  test('wrong mobile number is rejected', () {
    expect(() => parse(payload(phone: '+34699999999')), throwsStateError);
  });

  test('inactive line is rejected', () {
    expect(() => parse(payload(status: 'inactive')), throwsStateError);
  });

  test('duplicate package is rejected', () {
    expect(() => parse(payload(bonuses: [bonus(), bonus()])), throwsStateError);
  });

  test('inconsistent data amounts are rejected', () {
    expect(
      () => parse(payload(bonuses: [bonus(remaining: 30 * gb)])),
      throwsStateError,
    );
  });

  test('negative usage is rejected', () {
    expect(() => parse(payload(bonuses: [bonus(used: -1)])), throwsStateError);
  });

  test('empty package list is not zero usage', () {
    expect(() => parse(payload(bonuses: [])), throwsStateError);
  });

  test('fully consumed package is valid', () {
    final usage = parse(payload(bonuses: [bonus(used: 25 * gb, remaining: 0)]));

    expect(usage.remainingGb, 0);
    expect(usage.remainingRatio, 0);
  });

  test('missing timezone is rejected', () {
    expect(
      () => parse(payload(bonuses: [bonus(expiry: '2026-12-25T00:00:00')])),
      throwsStateError,
    );
  });
}
