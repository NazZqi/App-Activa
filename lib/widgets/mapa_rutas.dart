import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class MarcadorMapa {
  const MarcadorMapa({
    required this.punto,
    required this.color,
    required this.titulo,
    this.numero,
  });

  final LatLng punto;
  final Color color;
  final String titulo;

  /// Sin numero se dibuja un pin.
  final int? numero;
}

/// Mapa de OpenStreetMap con el trazado y las paradas.
class MapaRutas extends StatefulWidget {
  const MapaRutas({
    super.key,
    this.puntos = const [],
    this.marcadores = const [],
    this.colorRuta = Colors.blueAccent,
    this.encuadrar,
    this.lineas = const [],
  });

  /// Puntos a dejar a la vista cuando no hay trazado.
  final List<LatLng>? encuadrar;

  final List<LatLng> puntos;
  final List<MarcadorMapa> marcadores;
  final Color colorRuta;

  /// Tramos punteados, por ejemplo hacia el siguiente destino.
  final List<List<LatLng>> lineas;

  @override
  State<MapaRutas> createState() => _MapaRutasState();
}

class _MapaRutasState extends State<MapaRutas> {
  static const _valparaiso = LatLng(-33.0458, -71.6197);

  final _controlador = MapController();

  List<LatLng> _aLaVista(MapaRutas mapa) => mapa.encuadrar ?? mapa.puntos;

  // Si todos los puntos coinciden no hay nada que encuadrar.
  CameraFit? get _encuadre => _aLaVista(widget).toSet().length < 2
      ? null
      : CameraFit.coordinates(
          coordinates: _aLaVista(widget),
          padding: const EdgeInsets.all(60),
          maxZoom: 17,
        );

  @override
  void didUpdateWidget(MapaRutas anterior) {
    super.didUpdateWidget(anterior);
    final puntos = _aLaVista(widget);
    if (puntos.isEmpty || identical(_aLaVista(anterior), puntos)) return;
    final encuadre = _encuadre;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (encuadre != null) {
        _controlador.fitCamera(encuadre);
      } else if (widget.encuadrar != null) {
        _controlador.move(puntos.first, 15);
      }
    });
  }

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: _controlador,
      options: MapOptions(
        initialCenter: widget.encuadrar?.firstOrNull ?? _valparaiso,
        initialZoom: 13,
        initialCameraFit: _encuadre,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'cl.ruteando.app',
        ),
        if (widget.puntos.isNotEmpty)
          PolylineLayer(
            polylines: [
              Polyline(
                points: widget.puntos,
                color: widget.colorRuta,
                strokeWidth: 6,
              ),
            ],
          ),
        if (widget.lineas.isNotEmpty)
          PolylineLayer(
            polylines: [
              for (final linea in widget.lineas)
                Polyline(
                  points: linea,
                  color: widget.colorRuta,
                  strokeWidth: 3,
                  pattern: StrokePattern.dashed(segments: const [10, 8]),
                ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final marcador in widget.marcadores)
              Marker(
                point: marcador.punto,
                width: 36,
                height: 36,
                // El pin apunta con su base; el circulo va centrado.
                alignment: marcador.numero == null
                    ? Alignment.topCenter
                    : Alignment.center,
                child: Tooltip(
                  message: marcador.titulo,
                  child: marcador.numero == null
                      ? Icon(Icons.location_on, size: 36, color: marcador.color)
                      : CircleAvatar(
                          backgroundColor: Colors.white,
                          child: CircleAvatar(
                            radius: 15,
                            backgroundColor: marcador.color,
                            foregroundColor: Colors.white,
                            child: Text('${marcador.numero}'),
                          ),
                        ),
                ),
              ),
          ],
        ),
        // La licencia de OpenStreetMap exige mostrar el credito.
        const Align(
          alignment: Alignment.topRight,
          child: ColoredBox(
            color: Colors.white70,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                '© OpenStreetMap',
                style: TextStyle(fontSize: 11, color: Colors.black87),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
