import 'package:flutter_test/flutter_test.dart';
import 'package:sayyad_bashar/main.dart';

void main() {
  test('game items are defined', () {
    expect(items.length, 7);
    expect(items.first.name, 'قندرة');
  });
}
