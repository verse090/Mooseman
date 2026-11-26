import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mooseman/core/app_state.dart';
import 'package:mooseman/main.dart';
import 'package:mooseman/ui/common.dart';
import 'package:mooseman/ui/maker_state.dart';

Future<void> pumpApp(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = AppState();
  await t.pumpWidget(Scope(app: app, maker: MakerState(app), child: const MoosemanApp()));
  await t.pump();
}

Finder button(String label) => find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));

void main() {
  testWidgets('desktop layout shows every panel and both import buttons', (t) async {
    await pumpApp(t, const Size(1296, 768));
    expect(find.text('Assets'), findsWidgets);
    expect(find.text('Properties'), findsOneWidget);
    expect(button('Image').hitTestable(), findsOneWidget);
    expect(button('Background').hitTestable(), findsOneWidget);
    expect(find.text('Tags'), findsOneWidget);
  });

  testWidgets('phone layout has the bottom navigation and tabbed panel', (t) async {
    await pumpApp(t, const Size(400, 860));
    expect(find.text('Asset maker'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
  });
}
