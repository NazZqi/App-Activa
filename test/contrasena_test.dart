import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/roles.dart';

void main() {
  test('la contrasena temporal es aleatoria', () {
    final claves = List.generate(50, (_) => generarContrasenaTemporal());

    expect(claves.toSet().length, 50);
    expect(claves.every(RegExp(r'^[a-zA-Z2-9]{12}$').hasMatch), isTrue);
  });
}
