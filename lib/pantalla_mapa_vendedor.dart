import 'package:flutter/material.dart';

import 'colores.dart';
import 'directions_service.dart';
import 'location_service.dart' if (dart.library.js) 'location_service_web.dart';
import 'models/pedido.dart';
import 'services/pedidos_service.dart';
import 'widgets/mapa_rutas.dart';

/// La ruta del vendedor en el mapa: desde donde esta, por sus pedidos en el
/// orden de su lista.
class PantallaMapaVendedor extends StatefulWidget {
  const PantallaMapaVendedor({
    super.key,
    required this.repositorio,
    required this.vendedorEmail,
    this.ubicar,
    this.rutas,
  });

  final PedidosRepository repositorio;
  final String vendedorEmail;

  /// Se reemplazan en las pruebas.
  final Future<UbicacionActual> Function()? ubicar;
  final RutasOsm? rutas;

  @override
  State<PantallaMapaVendedor> createState() => _PantallaMapaVendedorState();
}

class _PantallaMapaVendedorState extends State<PantallaMapaVendedor> {
  /// Tope de paradas por consulta.
  static const _maximoParadas = 25;

  RutaCalculada? _ruta;
  List<Pedido> _pedidos = const [];
  List<MarcadorMapa> _marcadores = const [];
  String _estado = 'Buscando tu ruta...';
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _estado = 'Buscando tu ruta...';
    });
    try {
      final pendientes = ordenarRuta(
        await widget.repositorio.listar(vendedorEmail: widget.vendedorEmail),
      );
      final pedidos = pendientes.take(_maximoParadas).toList();
      if (pedidos.isEmpty) {
        _mostrar(estado: 'No tienes pedidos pendientes.');
        return;
      }

      // Sin GPS se dibuja igual, saliendo del local.
      var origen = origenActiva;
      var desde = 'Desde Activa (no pudimos ver tu ubicacion).';
      try {
        final posicion = await (widget.ubicar ?? obtenerUbicacionActual)()
            .timeout(const Duration(seconds: 20));
        origen = posicion.comoOrigen;
        desde = 'Desde donde estas.';
      } catch (e) {
        debugPrint('Sin ubicacion para el mapa: $e');
      }

      final ruta = await (widget.rutas ?? rutasOsm).calcular(
        origen: origen,
        paradas: [for (final pedido in pedidos) direccionParada(pedido)],
        optimizar: false,
        omitirNoEncontradas: true,
      );
      final sinUbicar = [
        for (var i = 0; i < pedidos.length; i++)
          if (!ruta.orden.contains(i)) pedidos[i].cliente,
      ];
      final avisos = [
        if (sinUbicar.isNotEmpty) 'No se ubico: ${sinUbicar.join(', ')}.',
        if (pendientes.length > pedidos.length)
          'Se muestran ${pedidos.length} de ${pendientes.length}.',
      ];
      _mostrar(
        estado:
            '$desde ${(ruta.distanciaMetros / 1000).toStringAsFixed(1)} km, '
            '${(ruta.duracionSegundos / 60).round()} min.'
            '${avisos.map((aviso) => ' $aviso').join()}',
        ruta: ruta,
        pedidos: pedidos,
      );
    } catch (e) {
      debugPrint('No se pudo cargar el mapa del vendedor: $e');
      _mostrar(
        estado: e is ErrorRuta ? e.mensaje : 'No se pudo cargar tu ruta.',
      );
    }
  }

  void _mostrar({
    required String estado,
    RutaCalculada? ruta,
    List<Pedido> pedidos = const [],
  }) {
    if (!mounted) return;
    setState(() {
      _cargando = false;
      _estado = estado;
      _ruta = ruta;
      _pedidos = pedidos;
      _marcadores = ruta == null
          ? const []
          : [
              MarcadorMapa(
                punto: ruta.puntos.first,
                color: azulActivaOscuro,
                titulo: 'Salida',
              ),
              // El numero es el de la lista, aunque falte alguno.
              for (var i = 0; i < ruta.orden.length; i++)
                MarcadorMapa(
                  punto: ruta.puntosParadas[i],
                  color: azulActiva,
                  numero: ruta.orden[i] + 1,
                  titulo: pedidos[ruta.orden[i]].cliente,
                ),
            ];
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi ruta en el mapa'),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _estado,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (_cargando) const LinearProgressIndicator(),
          Expanded(
            flex: 3,
            child: MapaRutas(
              puntos: _ruta?.puntos ?? const [],
              marcadores: _marcadores,
              colorRuta: azulActiva,
            ),
          ),
          if (_pedidos.isNotEmpty)
            Expanded(
              flex: 2,
              child: ListView(
                children: [
                  for (var i = 0; i < _pedidos.length; i++)
                    ListTile(
                      leading: CircleAvatar(child: Text('${i + 1}')),
                      title: Text(_pedidos[i].cliente),
                      subtitle: Text(
                        '${_pedidos[i].direccion}, ${_pedidos[i].zona}',
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
