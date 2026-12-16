import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'colores.dart';
import 'models/pedido.dart';
import 'services/pedidos_service.dart';
import 'widgets/mapa_rutas.dart';

/// El administrador ve donde esta cada repartidor.
class PantallaUbicaciones extends StatefulWidget {
  const PantallaUbicaciones({
    super.key,
    required this.repositorio,
    required this.cargarVendedores,
    this.drawer,
    this.actions,
  });

  final PedidosRepository repositorio;

  /// Cada vendedor trae al menos `correo` y `nombre`.
  final Future<List<Map<String, String>>> Function() cargarVendedores;
  final Widget? drawer;
  final List<Widget>? actions;

  @override
  State<PantallaUbicaciones> createState() => _PantallaUbicacionesState();
}

typedef _Repartidor = ({String correo, String nombre, Ubicacion? ubicacion});

class _PantallaUbicacionesState extends State<PantallaUbicaciones> {
  List<_Repartidor> _repartidores = const [];

  /// Solo cambia al aparecer alguien o al elegirlo, para no mover el mapa
  /// mientras se mira.
  List<LatLng> _encuadre = const [];
  String _ubicados = '';
  bool _cargando = true;
  bool _consultando = false;
  String? _error;
  Timer? _refresco;

  @override
  void initState() {
    super.initState();
    _cargar();
    _refresco = Timer.periodic(const Duration(seconds: 30), (_) => _cargar());
  }

  @override
  void dispose() {
    _refresco?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    if (_consultando) return;
    _consultando = true;
    try {
      final lista = <_Repartidor>[];
      for (final vendedor in await widget.cargarVendedores()) {
        final correo = vendedor['correo']?.toLowerCase().trim() ?? '';
        if (correo.isEmpty) continue;
        lista.add((
          correo: correo,
          nombre: vendedor['nombre'] ?? correo,
          ubicacion: await widget.repositorio.ubicacion(correo),
        ));
      }
      if (!mounted) return;
      final ubicados = [
        for (final r in lista)
          if (r.ubicacion != null) r.correo,
      ].join(',');
      setState(() {
        _repartidores = lista;
        if (ubicados != _ubicados) {
          _ubicados = ubicados;
          _encuadre = [
            for (final r in lista)
              if (r.ubicacion != null) _punto(r.ubicacion!),
          ];
        }
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudieron cargar las ubicaciones: $e');
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar las ubicaciones.';
      });
    } finally {
      _consultando = false;
    }
  }

  static LatLng _punto(Ubicacion u) => LatLng(u.lat, u.lng);

  String _hace(Ubicacion? ubicacion) {
    if (ubicacion == null) return 'Todavia no comparte su ubicacion.';
    final minutos = DateTime.now().difference(ubicacion.actualizado).inMinutes;
    if (minutos < 1) return 'Visto recien.';
    if (minutos < 60) return 'Visto hace $minutos min.';
    if (minutos < 1440) return 'Visto hace ${minutos ~/ 60} h.';
    return 'Visto hace ${minutos ~/ 1440} dias.';
  }

  Color _color(Ubicacion ubicacion) =>
      ubicacion.reciente(DateTime.now()) ? azulActiva : Colors.grey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('¿Donde esta el repartidor?'),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargar,
            icon: const Icon(Icons.refresh),
          ),
          ...?widget.actions,
        ],
      ),
      drawer: widget.drawer,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_cargando) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            flex: 3,
            child: MapaRutas(
              encuadrar: _encuadre,
              marcadores: [
                for (final r in _repartidores)
                  if (r.ubicacion != null)
                    MarcadorMapa(
                      punto: _punto(r.ubicacion!),
                      color: _color(r.ubicacion!),
                      titulo: r.nombre,
                    ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              child: !_cargando && _repartidores.isEmpty && _error == null
                  ? const Center(child: Text('No hay repartidores.'))
                  : ListView(
                      children: [
                        for (final r in _repartidores)
                          ListTile(
                            leading: Icon(
                              Icons.local_shipping,
                              color: r.ubicacion == null
                                  ? Colors.grey
                                  : _color(r.ubicacion!),
                            ),
                            title: Text(r.nombre),
                            subtitle: Text(_hace(r.ubicacion)),
                            onTap: r.ubicacion == null
                                ? null
                                : () => setState(
                                    () => _encuadre = [_punto(r.ubicacion!)],
                                  ),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
