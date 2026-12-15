import 'package:flutter/material.dart';
import 'package:flutter_hbb/custom/strip/models/key_def.dart';
import 'package:flutter_hbb/custom/strip/models/modifier_state.dart';
import 'package:flutter_hbb/custom/strip/widgets/key_cell.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the display key draws the screen number, not its label',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: KeyCell(
        keyDef: const KeyDef(
            label: 'Next display', keyName: '', type: KeyType.nextDisplay),
        modifierController: ModifierController(),
        onTap: () => taps++,
        child: const DisplayNumberIcon(
            number: 2, semanticLabel: 'Next display'),
      ),
    ));

    expect(find.byIcon(Icons.monitor), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Next display'), findsNothing);

    // A tap acts at once: there is no double-tap wait.
    await tester.tap(find.byType(KeyCell));
    expect(taps, 1);
  });
}
