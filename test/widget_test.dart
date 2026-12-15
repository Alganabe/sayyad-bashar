import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sayyad_bashar/main.dart';

void main() {
  testWidgets('starts', (t) async {
    await t.pumpWidget(const SayyadApp());
    expect(find.text('صيّاد بشار'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
