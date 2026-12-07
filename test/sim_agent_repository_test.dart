import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/sim_converter/sim_agent_repository.dart';

void main() {
  test('credit transfer cannot spend reserved funds or invalid amounts', () {
    final credit = <String, dynamic>{'currency': 'EUR', 'available_balance': '10.00', 'reserved_balance': '20.00'};
    expect(SimAgentRepository.canTransfer(credit, '10.00'), isTrue);
    for (final amount in ['10.01', '0', '-1', 'NaN', '1.001', '1e0']) {
      expect(SimAgentRepository.canTransfer(credit, amount), isFalse);
    }
    expect(SimAgentRepository.canTransfer({...credit, 'currency': 'USD'}, '1'), isFalse);
  });
  test('SIM Agent credit gate requires a verified EUR fee and balance', () {
    final credit = <String, dynamic>{'currency': 'EUR', 'provisioning_fee': '1.00', 'available_balance': '2.00'};
    expect(SimAgentRepository.canQueue(credit), isTrue);
    expect(SimAgentRepository.canQueue({...credit, 'available_balance': '0.99'}), isFalse);
    expect(SimAgentRepository.canQueue({...credit, 'currency': 'USD'}), isFalse);
    expect(SimAgentRepository.canQueue({...credit, 'provisioning_fee': 'NaN'}), isFalse);
    expect(SimAgentRepository.canQueue({}), isFalse);
  });
  test('pending SIM Agent job blocks duplicate profile selection', () {
    final jobs = <Map<String, dynamic>>[{'esim_id': 42, 'status': 'claimed'}, {'esim_id': 43, 'status': 'failed'}];
    expect(SimAgentRepository.pendingForEsim(jobs, 42), isTrue);
    expect(SimAgentRepository.pendingForEsim(jobs, 43), isFalse);
  });
  test('invalid remote payload is not interpreted as empty successful history', () {
    expect(() => SimAgentRepository.rows({'success': false, 'data': []}), throwsFormatException);
    expect(() => SimAgentRepository.rows({'success': true, 'data': {}}), throwsFormatException);
    expect(SimAgentRepository.rows({'success': true, 'data': []}), isEmpty);
  });
}
