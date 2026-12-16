import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ruteando_app/services/supabase_auth_service.dart';

/// Servicio con la sesion iniciada, un reloj manual y un refresh configurable.
Future<(SupabaseAuthService, List<String>, void Function(Duration))> _entrar({
  int estadoRenovacion = 200,
}) async {
  var ahora = DateTime(2026, 1, 1, 9);
  final renovaciones = <String>[];
  final servicio = SupabaseAuthService(
    ahora: () => ahora,
    client: MockClient((peticion) async {
      final renueva =
          peticion.url.queryParameters['grant_type'] == 'refresh_token';
      if (renueva) {
        renovaciones.add(jsonDecode(peticion.body)['refresh_token'] as String);
        if (estadoRenovacion != 200) {
          return http.Response('{}', estadoRenovacion);
        }
      }
      final n = renovaciones.length;
      return http.Response(
        jsonEncode({
          'access_token': 'acceso$n',
          'refresh_token': 'refresco$n',
          'expires_in': 3600,
          'user': {'id': '1', 'email': 'v@demo.cl'},
        }),
        200,
      );
    }),
  );
  await servicio.signInWithPassword(email: 'v@demo.cl', password: 'x');
  return (
    servicio,
    renovaciones,
    (Duration paso) => ahora = ahora.add(paso),
  );
}

void main() {
  test('renueva una sola vez cuando el token esta por vencer', () async {
    final (servicio, renovaciones, avanzar) = await _entrar();

    await servicio.asegurarSesion();
    expect(renovaciones, isEmpty);

    avanzar(const Duration(minutes: 59, seconds: 30));
    await Future.wait([servicio.asegurarSesion(), servicio.asegurarSesion()]);
    expect(renovaciones, ['refresco0']);
    expect(servicio.accessToken, 'acceso1');

    avanzar(const Duration(hours: 1));
    await servicio.asegurarSesion();
    expect(renovaciones, ['refresco0', 'refresco1']);
  });

  test('si Supabase rechaza el refresh, cierra la sesion y avisa', () async {
    final (servicio, _, avanzar) = await _entrar(estadoRenovacion: 400);
    final aviso = expectLater(servicio.sesionExpirada, emits(null));

    avanzar(const Duration(hours: 2));
    await servicio.asegurarSesion();

    expect(servicio.currentUser, isNull);
    await aviso;
  });

  test('cerrar sesion con el token vencido lo renueva antes', () async {
    final (servicio, renovaciones, avanzar) = await _entrar();

    avanzar(const Duration(hours: 2));
    await servicio.signOut();

    expect(renovaciones, ['refresco0']);
    expect(servicio.currentUser, isNull);
  });

  test('un error del servidor no cierra la sesion', () async {
    final (servicio, _, avanzar) = await _entrar(estadoRenovacion: 503);

    avanzar(const Duration(hours: 2));
    await servicio.asegurarSesion();

    expect(servicio.currentUser, isNotNull);
    expect(servicio.accessToken, 'acceso0');
  });
}
