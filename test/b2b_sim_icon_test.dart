import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/design_system/components/b2b_sim_icon.dart';

void main() {
  for (final name in ['physical_sim', 'esim']) {
    test('$name PNG registered', () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      final bytes = await rootBundle.load('assets/icons/$name.png');

      expect(bytes.lengthInBytes, greaterThan(100));
      expect(bytes.getUint32(0), 0x89504e47);
    });
  }

  testWidgets('physical SIM image selected', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: B2BSimIcon(physical: true))),
    );

    final image = tester.widget<Image>(find.byType(Image));

    expect(
      (image.image as AssetImage).assetName,
      'assets/icons/physical_sim.png',
    );
  });

  testWidgets('eSIM image selected', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: B2BSimIcon(physical: false))),
    );

    final image = tester.widget<Image>(find.byType(Image));

    expect((image.image as AssetImage).assetName, 'assets/icons/esim.png');
  });
}
