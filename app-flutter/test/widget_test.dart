import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:swift_xing_zhi/main.dart';

void main() {
  testWidgets('XingZhi app renders home page', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await BackendConfig.load();
    await tester.pumpWidget(const XingZhiApp());
    expect(find.text('行智'), findsWidgets);
    expect(find.text('一键求助'), findsWidgets);
  });
}
