import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ruteando_app/services/supabase_rest_service.dart';

/// Supabase REST en memoria para las pruebas de pantallas: guarda filas por
/// tabla y entiende los filtros `eq.` que usa la app.
class FalsoSupabase {
  FalsoSupabase([Map<String, List<Map<String, dynamic>>> tablas = const {}])
    : tablas = {
        for (final tabla in tablas.entries)
          tabla.key: [
            for (final fila in tabla.value) {...fila},
          ],
      };

  final Map<String, List<Map<String, dynamic>>> tablas;

  /// Deja la app hablando con este Supabase; devuelve el cliente anterior.
  SupabaseRestService instalar() {
    final anterior = supabaseRest;
    supabaseRest = SupabaseRestService(
      client: MockClient(_responder),
      restUrl: 'https://falso.test/rest/v1/',
      anonKey: 'clave-de-prueba',
    );
    return anterior;
  }

  List<Map<String, dynamic>> filas(String tabla) =>
      tablas.putIfAbsent(tabla, () => []);

  Map<String, dynamic>? fila(String tabla, String id) {
    for (final fila in filas(tabla)) {
      if (fila['id'] == id) return fila;
    }
    return null;
  }

  bool _cumple(Map<String, dynamic> fila, Map<String, String> consulta) {
    for (final filtro in consulta.entries) {
      if (const {
        'select',
        'limit',
        'order',
        'on_conflict',
      }.contains(filtro.key)) {
        continue;
      }
      if (!filtro.value.startsWith('eq.')) {
        throw UnsupportedError('Filtro sin soporte: ${filtro.value}');
      }
      if ('${fila[filtro.key]}' != filtro.value.substring(3)) return false;
    }
    return true;
  }

  http.Response _json(Object cuerpo, [int estado = 200]) => http.Response(
    jsonEncode(cuerpo),
    estado,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Future<http.Response> _responder(http.Request peticion) async {
    final tabla = peticion.url.pathSegments.last;
    final consulta = peticion.url.queryParameters;
    final lista = filas(tabla);

    switch (peticion.method) {
      case 'GET':
        var resultado = lista.where((f) => _cumple(f, consulta)).toList();
        final limite = int.tryParse(consulta['limit'] ?? '');
        if (limite != null && resultado.length > limite) {
          resultado = resultado.sublist(0, limite);
        }
        return _json(resultado);
      case 'POST':
        final cuerpo = jsonDecode(peticion.body);
        final nuevas = cuerpo is List ? cuerpo : [cuerpo];
        final clave = consulta['on_conflict'] ?? 'id';
        final unir = (peticion.headers['Prefer'] ?? '').contains(
          'merge-duplicates',
        );
        for (final nueva in nuevas.cast<Map<String, dynamic>>()) {
          final i = lista.indexWhere((f) => f[clave] == nueva[clave]);
          if (i < 0) {
            lista.add({...nueva});
          } else if (unir) {
            lista[i] = {...lista[i], ...nueva};
          }
        }
        return _json(const [], 201);
      case 'PATCH':
        final cambios = jsonDecode(peticion.body) as Map<String, dynamic>;
        final tocadas = <Map<String, dynamic>>[];
        for (var i = 0; i < lista.length; i++) {
          if (!_cumple(lista[i], consulta)) continue;
          lista[i] = {...lista[i], ...cambios};
          tocadas.add(lista[i]);
        }
        return _json(tocadas);
      case 'DELETE':
        final borradas = lista.where((f) => _cumple(f, consulta)).toList();
        lista.removeWhere((f) => _cumple(f, consulta));
        return _json(borradas);
    }
    return _json({'message': 'Metodo sin soporte'}, 405);
  }
}
