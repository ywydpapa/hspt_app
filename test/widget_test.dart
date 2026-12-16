import 'package:flutter_test/flutter_test.dart';
import 'package:hspt_app/main.dart';

void main() {
  testWidgets('renders login screen for hspt_app', (WidgetTester tester) async {
    await tester.pumpWidget(const HsptApp());

    expect(find.text('스마트 수배전반 관리 앱'), findsOneWidget);
    expect(find.text('로그인'), findsOneWidget);
    expect(find.text('서버 URL'), findsOneWidget);
    expect(find.text('http://hspt.biz-core.co.kr'), findsOneWidget);
  });
}
