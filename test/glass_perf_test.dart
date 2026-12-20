import 'package:bpm_app/core/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // یک تاری برای هر کارت، با لیستِ بلندِ داشبورد گوشی‌های ضعیف را هنگ می‌کرد
  testWidgets('list cards do not add a BackdropFilter each', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [GlassBox(child: Text('a')), GlassBox(child: Text('b'))],
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
