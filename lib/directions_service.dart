// Rutas con servicios libres sobre OpenStreetMap, sin claves:
// Nominatim busca las direcciones y OSRM calcula distancias y trazado.
// Los servidores publicos son para uso moderado; para trabajo diario conviene
// cambiar [RutasOsm.nominatim] y [RutasOsm.osrm] por un servicio propio.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

enum CriterioRuta { tiempo, distancia, combustible }

/// Litros estimados para un recorrido.
double consumoEstimado(num metros, num segundos) =>
    (metros / 1000 * 0.11) + (segundos / 3600 * 0.65);

class RutaCalculada {
  const RutaCalculada({
    required this.distanciaMetros,
    required this.duracionSegundos,
    required this.puntos,
    required this.puntosParadas,
    required this.orden,
    this.distanciaOriginalMetros,
    this.duracionOriginalSegundos,
  });

  final int distanciaMetros;
  final int duracionSegundos;

  /// Trazado por las calles.
  final List<LatLng> puntos;

  /// Ubicacion de cada parada, en el orden de visita.
  final List<LatLng> puntosParadas;

  /// Indices de las paradas recibidas, en el orden de visita.
  final List<int> orden;

  /// Lo que costaba visitarlas en el orden recibido, para estimar el ahorro.
  final int? distanciaOriginalMetros;
  final int? duracionOriginalSegundos;
}

class ErrorRuta implements Exception {
  const ErrorRuta(this.mensaje);

  final String mensaje;

  @override
  String toString() => mensaje;
}

class DireccionNoEncontrada extends ErrorRuta {
  const DireccionNoEncontrada(super.mensaje);
}

class RutasOsm {
  RutasOsm({
    http.Client? cliente,
    this.pausaBusqueda = const Duration(milliseconds: 1100),
  }) : _cliente = cliente ?? http.Client();

  static const nominatim = 'https://nominatim.openstreetmap.org';
  static const osrm = 'https://router.project-osrm.org';
  static const _espera = Duration(seconds: 15);

  final http.Client _cliente;

  /// Nominatim admite como maximo una busqueda por segundo.
  final Duration pausaBusqueda;
  final Map<String, LatLng> _ubicaciones = {};
  DateTime? _ultimaBusqueda;

  /// Ordena [paradas] para recorrerlas desde [origen] sin volver al inicio.
  /// Con [optimizar] en false respeta el orden recibido.
  Future<RutaCalculada> calcular({
    required String origen,
    required List<String> paradas,
    CriterioRuta criterio = CriterioRuta.tiempo,
    bool optimizar = true,
    // Las paradas que no se ubiquen quedan fuera en vez de fallar todo; las
    // que entran se leen en [RutaCalculada.orden].
    bool omitirNoEncontradas = false,
    void Function(int buscadas, int total)? alBuscar,
  }) async {
    final textos = [origen, ...paradas];
    final puntos = <LatLng>[];
    final incluidas = <int>[];
    for (var i = 0; i < textos.length; i++) {
      alBuscar?.call(i + 1, textos.length);
      try {
        puntos.add(await _ubicar(textos[i]));
        if (i > 0) incluidas.add(i - 1);
      } on DireccionNoEncontrada {
        if (i == 0 || !omitirNoEncontradas) rethrow;
      }
    }
    if (incluidas.isEmpty) {
      throw const ErrorRuta('No se encontro ninguna de las direcciones.');
    }

    // Posiciones dentro de las incluidas.
    var orden = List<int>.generate(incluidas.length, (i) => i);
    int? distanciaOriginal;
    int? duracionOriginal;
    if (optimizar && incluidas.length > 1) {
      final tabla = await _pedir(
        '$osrm/table/v1/driving/${_coordenadas(puntos)}'
        '?annotations=duration,distance',
      );
      final distancias = _matriz(tabla['distances']);
      final duraciones = _matriz(tabla['durations']);
      final costos = [
        for (var i = 0; i < puntos.length; i++)
          [
            for (var j = 0; j < puntos.length; j++)
              switch (criterio) {
                CriterioRuta.tiempo => duraciones[i][j],
                CriterioRuta.distancia => distancias[i][j],
                CriterioRuta.combustible => consumoEstimado(
                  distancias[i][j],
                  duraciones[i][j],
                ),
              },
          ],
      ];
      // Los nodos 1..n de la matriz son las paradas 0..n-1.
      orden = [for (final nodo in ordenarParadas(costos)) nodo - 1];
      final entrada = List<int>.generate(puntos.length, (i) => i);
      distanciaOriginal = _recorrido(distancias, entrada).round();
      duracionOriginal = _recorrido(duraciones, entrada).round();
    }

    final enOrden = [for (final i in orden) puntos[i + 1]];
    final respuesta = await _pedir(
      '$osrm/route/v1/driving/${_coordenadas([puntos.first, ...enOrden])}'
      '?overview=full&geometries=geojson',
    );
    final rutas = respuesta['routes'];
    if (rutas is! List || rutas.isEmpty) {
      throw const ErrorRuta('No hay un camino entre esas direcciones.');
    }
    final ruta = rutas.first as Map;

    return RutaCalculada(
      distanciaMetros: (ruta['distance'] as num).round(),
      duracionSegundos: (ruta['duration'] as num).round(),
      puntos: [
        for (final par in (ruta['geometry'] as Map)['coordinates'] as List)
          LatLng(
            ((par as List)[1] as num).toDouble(),
            (par[0] as num).toDouble(),
          ),
      ],
      puntosParadas: enOrden,
      orden: [for (final i in orden) incluidas[i]],
      distanciaOriginalMetros: distanciaOriginal,
      duracionOriginalSegundos: duracionOriginal,
    );
  }

  Future<LatLng> _ubicar(String texto) async {
    // La ubicacion actual llega como "latitud,longitud".
    final coordenadas = RegExp(
      r'^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$',
    ).firstMatch(texto);
    if (coordenadas != null) {
      return LatLng(
        double.parse(coordenadas[1]!),
        double.parse(coordenadas[2]!),
      );
    }

    final clave = texto.trim().toLowerCase();
    final conocida = _ubicaciones[clave];
    if (conocida != null) return conocida;

    // El turno se reserva antes de esperar, para que dos calculos a la vez
    // no busquen juntos.
    final ahora = DateTime.now();
    var turno = _ultimaBusqueda?.add(pausaBusqueda) ?? ahora;
    if (turno.isBefore(ahora)) turno = ahora;
    _ultimaBusqueda = turno;
    if (turno.isAfter(ahora)) {
      await Future<void>.delayed(turno.difference(ahora));
    }

    final resultados = await _pedirJson(
      Uri.parse('$nominatim/search').replace(
        queryParameters: {'q': texto, 'format': 'jsonv2', 'limit': '1'},
      ),
    );
    if (resultados is! List || resultados.isEmpty) {
      throw DireccionNoEncontrada('No se encontro la direccion "$texto".');
    }
    final primero = resultados.first as Map;
    return _ubicaciones[clave] = LatLng(
      double.parse(primero['lat'].toString()),
      double.parse(primero['lon'].toString()),
    );
  }

  Future<Map<String, dynamic>> _pedir(String url) async {
    final respuesta = await _pedirJson(Uri.parse(url));
    if (respuesta is! Map<String, dynamic> || respuesta['code'] != 'Ok') {
      throw const ErrorRuta('El servicio de rutas no pudo calcular la ruta.');
    }
    return respuesta;
  }

  Future<dynamic> _pedirJson(Uri url) async {
    // Fuera del navegador Nominatim exige que la app se identifique.
    final respuesta = await _cliente
        .get(url, headers: kIsWeb ? null : {'User-Agent': 'ruteando_app/1.0'})
        .timeout(_espera);
    // OSRM responde 400 cuando no hay camino: reintentar no sirve.
    if (respuesta.statusCode == 400 &&
        (respuesta.body.contains('NoRoute') ||
            respuesta.body.contains('NoSegment'))) {
      throw const ErrorRuta('No hay un camino entre esas direcciones.');
    }
    if (respuesta.statusCode != 200) {
      throw ErrorRuta(
        'El servicio de mapas respondio ${respuesta.statusCode}. '
        'Espera un momento e intenta de nuevo.',
      );
    }
    return jsonDecode(utf8.decode(respuesta.bodyBytes));
  }

  String _coordenadas(List<LatLng> puntos) =>
      puntos.map((p) => '${p.longitude},${p.latitude}').join(';');

  List<List<double>> _matriz(dynamic filas) => [
    for (final fila in filas as List)
      [
        // Un tramo sin camino llega como null.
        for (final valor in fila as List) (valor as num?)?.toDouble() ?? 1e12,
      ],
  ];
}

double _recorrido(List<List<double>> costos, List<int> nodos) {
  var total = 0.0;
  for (var i = 1; i < nodos.length; i++) {
    total += costos[nodos[i - 1]][nodos[i]];
  }
  return total;
}

/// Orden de los nodos 1..n que minimiza el recorrido partiendo del nodo 0.
/// Exacto hasta 12 paradas; con mas usa el vecino cercano y lo mejora.
List<int> ordenarParadas(List<List<double>> costos) {
  final n = costos.length - 1;
  if (n <= 1) return [for (var i = 1; i <= n; i++) i];
  return n <= 12 ? _ordenExacto(costos, n) : _ordenAproximado(costos, n);
}

List<int> _ordenExacto(List<List<double>> costos, int n) {
  final total = 1 << n;
  final mejor = List.generate(total, (_) => List.filled(n, double.infinity));
  final previo = List.generate(total, (_) => List.filled(n, -1));
  for (var i = 0; i < n; i++) {
    mejor[1 << i][i] = costos[0][i + 1];
  }
  for (var visitados = 1; visitados < total; visitados++) {
    for (var ultimo = 0; ultimo < n; ultimo++) {
      final base = mejor[visitados][ultimo];
      if (base == double.infinity) continue;
      for (var s = 0; s < n; s++) {
        if (visitados & (1 << s) != 0) continue;
        final siguiente = visitados | (1 << s);
        final costo = base + costos[ultimo + 1][s + 1];
        if (costo < mejor[siguiente][s]) {
          mejor[siguiente][s] = costo;
          previo[siguiente][s] = ultimo;
        }
      }
    }
  }

  var ultimo = 0;
  for (var i = 1; i < n; i++) {
    if (mejor[total - 1][i] < mejor[total - 1][ultimo]) ultimo = i;
  }
  final orden = <int>[];
  var visitados = total - 1;
  while (ultimo != -1) {
    orden.add(ultimo + 1);
    final anterior = previo[visitados][ultimo];
    visitados &= ~(1 << ultimo);
    ultimo = anterior;
  }
  return orden.reversed.toList();
}

List<int> _ordenAproximado(List<List<double>> costos, int n) {
  final libres = {for (var i = 1; i <= n; i++) i};
  var orden = <int>[];
  var actual = 0;
  while (libres.isNotEmpty) {
    actual = libres.reduce(
      (a, b) => costos[actual][a] <= costos[actual][b] ? a : b,
    );
    libres.remove(actual);
    orden.add(actual);
  }

  double costo(List<int> nodos) => _recorrido(costos, [0, ...nodos]);
  var mejorCosto = costo(orden);
  var mejoro = true;
  while (mejoro) {
    mejoro = false;
    // Invertir un tramo o mover una parada, mientras acorte el recorrido.
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        if (i == j) continue;
        final desde = math.min(i, j);
        final hasta = math.max(i, j) + 1;
        final invertido = [...orden]
          ..setRange(desde, hasta, orden.sublist(desde, hasta).reversed);
        final movido = [...orden];
        movido.insert(j, movido.removeAt(i));
        for (final candidato in [invertido, movido]) {
          final nuevo = costo(candidato);
          if (nuevo < mejorCosto - 1e-9) {
            orden = candidato;
            mejorCosto = nuevo;
            mejoro = true;
          }
        }
      }
    }
  }
  return orden;
}

/// Servicio compartido: conserva las direcciones ya buscadas.
final rutasOsm = RutasOsm();
