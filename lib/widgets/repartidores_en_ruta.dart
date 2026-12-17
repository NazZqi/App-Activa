import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../colores.dart';
import '../directions_service.dart' show RutaCalculada;
import '../models/pedido.dart';
import '../pantalla_vendedor.dart' show resumenCierre;
import 'mapa_rutas.dart';

/// Con menos de esto desde el ultimo GPS se considera "en vivo".
const vivoHasta = Duration(minutes: 2);

/// La ruta que se calculo para un repartidor, a la espera de que el
/// administrador la envie.
class PropuestaRuta {
  const PropuestaRuta({
    required this.correo,
    required this.origen,
    required this.motivo,
    required this.ruta,
    required this.paradas,
    this.omitidos = 0,
  });

  final String correo;
  final String origen;

  /// Por que parte de ahi (Activa, su GPS o su ultima entrega).
  final String motivo;
  final RutaCalculada ruta;

  /// Los pedidos en el orden en que se visitan.
  final List<Pedido> paradas;

  /// Pendientes que no entraron por el limite de paradas.
  final int omitidos;

  List<String> get ids => [for (final pedido in paradas) pedido.id];
}

/// Pedidos del dia de un repartidor y su ultima ubicacion conocida.
class AvanceRepartidor {
  const AvanceRepartidor({
    required this.correo,
    required this.nombre,
    required this.entregados,
    required this.pendientes,
    this.gps,
  });

  final String correo;
  final String nombre;

  /// Completados hoy, del primero al ultimo.
  final List<Pedido> entregados;

  /// Sin cerrar, en el orden de la ruta.
  final List<Pedido> pendientes;
  final Ubicacion? gps;

  Pedido? get siguiente => pendientes.firstOrNull;
  Pedido? get ultimaEntrega => entregados.lastOrNull;
  int get total => entregados.length + pendientes.length;

  bool enVivo(DateTime ahora) =>
      gps != null && ahora.difference(gps!.actualizado) < vivoHasta;

  bool gpsReciente(DateTime ahora) => gps?.reciente(ahora) ?? false;
}

bool _mismoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Agrupa los pedidos por repartidor: los de la lista y los que tengan pedidos
/// aunque ya no esten en ella. Primero quienes tienen pedidos hoy.
List<AvanceRepartidor> avancePorRepartidor({
  required List<Map<String, String>> vendedores,
  required List<Pedido> pedidos,
  required Map<String, Ubicacion> ubicaciones,
  required DateTime ahora,
}) {
  final nombres = <String, String>{};
  for (final vendedor in vendedores) {
    final correo = vendedor['correo']?.toLowerCase().trim() ?? '';
    if (correo.isNotEmpty) nombres[correo] = vendedor['nombre'] ?? correo;
  }
  for (final pedido in pedidos) {
    final correo = pedido.vendedorEmail.toLowerCase().trim();
    if (correo.isNotEmpty) nombres.putIfAbsent(correo, () => correo);
  }

  final avances = [
    for (final MapEntry(key: correo, value: nombre) in nombres.entries)
      () {
        final propios = pedidos
            .where((p) => p.vendedorEmail.toLowerCase().trim() == correo)
            .toList();
        final entregados =
            propios.where((p) {
              final fecha = p.fechaCompletado?.toLocal();
              return p.completado && fecha != null && _mismoDia(fecha, ahora);
            }).toList()..sort(
              (a, b) => a.fechaCompletado!.compareTo(b.fechaCompletado!),
            );
        return AvanceRepartidor(
          correo: correo,
          nombre: nombre,
          entregados: entregados,
          pendientes: ordenarRuta(propios),
          gps: ubicaciones[correo],
        );
      }(),
  ];
  avances.sort((a, b) {
    final conPedidos = (b.total > 0 ? 1 : 0) - (a.total > 0 ? 1 : 0);
    if (conPedidos != 0) return conPedidos;
    return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
  });
  return avances;
}

String _hora(DateTime fecha) {
  final local = fecha.toLocal();
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(local.hour)}:${dos(local.minute)}';
}

/// Donde esta o, sin GPS reciente, donde estuvo y hacia donde va.
String estadoUbicacion(AvanceRepartidor avance, DateTime ahora) {
  final siguiente = avance.siguiente;
  final destino = siguiente == null ? '' : ', va hacia ${siguiente.direccion}';
  if (avance.enVivo(ahora)) return 'En vivo$destino';
  if (avance.gpsReciente(ahora)) {
    final minutos = ahora.difference(avance.gps!.actualizado).inMinutes;
    return 'Visto hace $minutos min$destino';
  }
  final ultima = avance.ultimaEntrega;
  if (ultima != null) {
    return 'Aproximado: ultima entrega ${_hora(ultima.fechaCompletado!)} '
        'en ${ultima.direccion}$destino';
  }
  if (siguiente != null) {
    return 'Sin ubicacion todavia; su primer pedido es ${siguiente.direccion}';
  }
  return 'Sin pedidos ni ubicacion.';
}

/// Mapa con cada repartidor y, al lado o debajo, su avance del dia.
class RepartidoresEnRuta extends StatefulWidget {
  const RepartidoresEnRuta({
    super.key,
    required this.avances,
    required this.ubicar,
    required this.onEliminar,
    this.onEditar,
    this.ahora,
    this.propuesta,
    this.optimizando,
    this.progreso = '',
    this.onOptimizar,
    this.onEnviarOrden,
    this.onDescartarRuta,
  });

  final List<AvanceRepartidor> avances;

  /// Coordenadas de una direccion; null si no se encuentra.
  final Future<LatLng?> Function(String direccion) ubicar;
  final void Function(Pedido pedido) onEliminar;
  final void Function(Pedido pedido)? onEditar;

  /// Se fija en las pruebas.
  final DateTime Function()? ahora;

  /// Ruta calculada que se dibuja en el mapa hasta enviarla o descartarla.
  final PropuestaRuta? propuesta;

  /// Correo del repartidor cuya ruta se esta calculando.
  final String? optimizando;
  final String progreso;
  final void Function(AvanceRepartidor avance)? onOptimizar;
  final VoidCallback? onEnviarOrden;
  final VoidCallback? onDescartarRuta;

  @override
  State<RepartidoresEnRuta> createState() => _RepartidoresEnRutaState();
}

class _RepartidoresEnRutaState extends State<RepartidoresEnRuta> {
  /// Direcciones ya buscadas; null si no se encontraron.
  final Map<String, LatLng?> _puntos = {};
  final Set<String> _buscando = {};

  /// Solo cambia al aparecer alguien en el mapa o al elegirlo, para no mover
  /// la vista mientras se mira.
  List<LatLng> _encuadre = const [];
  String _ubicados = '';

  DateTime get _ahora => widget.ahora?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _buscarDirecciones();
  }

  @override
  void didUpdateWidget(RepartidoresEnRuta anterior) {
    super.didUpdateWidget(anterior);
    _buscarDirecciones();
  }

  Future<void> _buscarDirecciones() async {
    final ahora = _ahora;
    final faltan = <String>{
      for (final avance in widget.avances) ...[
        if (!avance.gpsReciente(ahora) && avance.ultimaEntrega != null)
          direccionParada(avance.ultimaEntrega!),
        if (avance.siguiente != null) direccionParada(avance.siguiente!),
      ],
    }.where((d) => !_puntos.containsKey(d) && !_buscando.contains(d));
    for (final direccion in faltan.toList()) {
      _buscando.add(direccion);
      LatLng? punto;
      try {
        punto = await widget.ubicar(direccion);
      } catch (e) {
        debugPrint('No se encontro "$direccion": $e');
      }
      _buscando.remove(direccion);
      if (!mounted) return;
      setState(() => _puntos[direccion] = punto);
    }
  }

  /// Donde dibujar al repartidor y si es su posicion real.
  ({LatLng punto, bool real})? _posicion(AvanceRepartidor avance) {
    final gps = avance.gps;
    if (gps != null && avance.gpsReciente(_ahora)) {
      return (punto: LatLng(gps.lat, gps.lng), real: true);
    }
    final ultima = avance.ultimaEntrega;
    final punto = ultima == null ? null : _puntos[direccionParada(ultima)];
    return punto == null ? null : (punto: punto, real: false);
  }

  LatLng? _destino(AvanceRepartidor avance) {
    final siguiente = avance.siguiente;
    return siguiente == null ? null : _puntos[direccionParada(siguiente)];
  }

  void _centrar(AvanceRepartidor avance) {
    final posicion = _posicion(avance)?.punto ?? _destino(avance);
    if (posicion == null) return;
    setState(() => _encuadre = [posicion]);
  }

  @override
  Widget build(BuildContext context) {
    final ahora = _ahora;
    final marcadores = <MarcadorMapa>[];
    final lineas = <List<LatLng>>[];
    for (final avance in widget.avances) {
      final posicion = _posicion(avance);
      final destino = _destino(avance);
      if (posicion != null) {
        marcadores.add(
          MarcadorMapa(
            punto: posicion.punto,
            color: avance.enVivo(ahora)
                ? azulActiva
                : posicion.real
                ? azulActivaMedio
                : Colors.grey,
            titulo: posicion.real
                ? avance.nombre
                : '${avance.nombre} (aproximado)',
          ),
        );
      }
      if (destino != null) {
        marcadores.add(
          MarcadorMapa(
            punto: destino,
            color: Colors.orange,
            titulo: '${avance.nombre}: ${avance.siguiente!.cliente}',
          ),
        );
        if (posicion != null) lineas.add([posicion.punto, destino]);
      }
    }

    final ubicados = [for (final m in marcadores) m.punto].join(';');
    if (ubicados != _ubicados) {
      _ubicados = ubicados;
      _encuadre = [for (final m in marcadores) m.punto];
    }

    final propuesta = widget.propuesta;
    // Con una ruta calculada el mapa muestra solo ese recorrido.
    final mapa = propuesta == null
        ? MapaRutas(
            encuadrar: _encuadre,
            marcadores: marcadores,
            lineas: lineas,
          )
        : MapaRutas(
            puntos: propuesta.ruta.puntos,
            colorRuta: azulActiva,
            marcadores: [
              MarcadorMapa(
                punto: propuesta.ruta.puntos.first,
                color: azulActiva,
                titulo: 'Origen: ${propuesta.origen}',
              ),
              for (final (i, parada) in propuesta.paradas.indexed)
                MarcadorMapa(
                  punto: propuesta.ruta.puntosParadas[i],
                  color: i == propuesta.paradas.length - 1
                      ? Colors.red
                      : Colors.blue,
                  numero: i + 1,
                  titulo: '${parada.cliente} · ${parada.direccion}',
                ),
            ],
          );
    final lista = widget.avances.isEmpty
        ? const Center(child: Text('No hay repartidores.'))
        : ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              for (final avance in widget.avances)
                _TarjetaRepartidor(
                  avance: avance,
                  ahora: ahora,
                  onTap: () => _centrar(avance),
                  onEliminar: widget.onEliminar,
                  onEditar: widget.onEditar,
                  propuesta: propuesta?.correo == avance.correo
                      ? propuesta
                      : null,
                  calculando: widget.optimizando == avance.correo,
                  progreso: widget.progreso,
                  // Mientras se calcula o se revisa una ruta no se abre otra.
                  onOptimizar:
                      widget.onOptimizar == null ||
                          widget.optimizando != null ||
                          propuesta != null
                      ? null
                      : () => widget.onOptimizar!(avance),
                  onEnviarOrden: widget.onEnviarOrden,
                  onDescartarRuta: widget.onDescartarRuta,
                ),
            ],
          );

    return LayoutBuilder(
      builder: (context, restricciones) {
        if (restricciones.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: mapa),
              SizedBox(width: 440, child: lista),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 260, child: mapa),
            Expanded(child: lista),
          ],
        );
      },
    );
  }
}

class _TarjetaRepartidor extends StatelessWidget {
  const _TarjetaRepartidor({
    required this.avance,
    required this.ahora,
    required this.onTap,
    required this.onEliminar,
    this.onEditar,
    this.propuesta,
    this.calculando = false,
    this.progreso = '',
    this.onOptimizar,
    this.onEnviarOrden,
    this.onDescartarRuta,
  });

  final AvanceRepartidor avance;
  final DateTime ahora;
  final VoidCallback onTap;
  final void Function(Pedido pedido) onEliminar;
  final void Function(Pedido pedido)? onEditar;
  final PropuestaRuta? propuesta;
  final bool calculando;
  final String progreso;

  /// Null mientras no se pueda calcular otra ruta.
  final VoidCallback? onOptimizar;
  final VoidCallback? onEnviarOrden;
  final VoidCallback? onDescartarRuta;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final total = avance.total;
    final hechos = avance.entregados.length;
    final enEspera =
        avance.pendientes.length - (avance.siguiente == null ? 0 : 1);
    final enVivo = avance.enVivo(ahora);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            onTap: onTap,
            leading: CircleAvatar(
              backgroundColor: enVivo
                  ? azulActiva
                  : colores.surfaceContainerHighest,
              foregroundColor: enVivo ? Colors.white : colores.onSurfaceVariant,
              child: const Icon(Icons.local_shipping),
            ),
            title: Text(
              avance.nombre,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(estadoUbicacion(avance, ahora)),
            trailing: total == 0
                ? null
                : Text(
                    '${(hechos * 100 / total).round()}%',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
          ),
          if (total > 0) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: hechos / total,
                  minHeight: 8,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('$hechos de $total entregados hoy'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _Conteo(valor: enEspera, etiqueta: 'Pendientes'),
                  _Conteo(
                    valor: avance.siguiente == null ? 0 : 1,
                    etiqueta: 'Siguiente',
                    color: Colors.orange,
                  ),
                  _Conteo(
                    valor: hechos,
                    etiqueta: 'Entregados',
                    color: Colors.green,
                  ),
                ],
              ),
            ),
            ExpansionTile(
              title: Text('Pedidos ($total)'),
              initiallyExpanded: true,
              children: [
                for (final (i, pedido) in avance.entregados.indexed)
                  _FilaPedido(numero: i + 1, pedido: pedido),
                for (final (i, pedido) in avance.pendientes.indexed)
                  _FilaPedido(
                    numero: hechos + i + 1,
                    pedido: pedido,
                    siguiente: i == 0,
                    onEliminar: () => onEliminar(pedido),
                    onEditar: onEditar == null ? null : () => onEditar!(pedido),
                  ),
              ],
            ),
            if (propuesta != null)
              _RutaPropuesta(
                propuesta: propuesta!,
                onEnviar: onEnviarOrden,
                onDescartar: onDescartarRuta,
              )
            else if (calculando)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        progreso.isEmpty ? 'Calculando la ruta...' : progreso,
                      ),
                    ),
                  ],
                ),
              )
            else if (avance.pendientes.length >= 2)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: onOptimizar,
                    icon: const Icon(Icons.alt_route),
                    label: const Text('Optimizar ruta'),
                  ),
                ),
              ),
          ] else
            const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Resumen de la ruta calculada y los botones para enviarla o descartarla.
class _RutaPropuesta extends StatelessWidget {
  const _RutaPropuesta({
    required this.propuesta,
    required this.onEnviar,
    required this.onDescartar,
  });

  final PropuestaRuta propuesta;
  final VoidCallback? onEnviar;
  final VoidCallback? onDescartar;

  @override
  Widget build(BuildContext context) {
    final ruta = propuesta.ruta;
    final km = (ruta.distanciaMetros / 1000).toStringAsFixed(1);
    final minutos = (ruta.duracionSegundos / 60).round();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: azulActiva.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ruta propuesta: ${propuesta.paradas.length} paradas · $km km · '
            '$minutos min',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(propuesta.motivo),
          if (propuesta.omitidos > 0)
            Text(
              'La ruta admite ${propuesta.paradas.length} paradas: '
              'quedaron ${propuesta.omitidos} pedidos al final.',
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: onEnviar,
                icon: const Icon(Icons.send),
                label: const Text('Enviar orden'),
              ),
              TextButton(
                onPressed: onDescartar,
                child: const Text('Descartar'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Conteo extends StatelessWidget {
  const _Conteo({required this.valor, required this.etiqueta, this.color});

  final int valor;
  final String etiqueta;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '$valor',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color),
        ),
        Text(etiqueta, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _FilaPedido extends StatelessWidget {
  const _FilaPedido({
    required this.numero,
    required this.pedido,
    this.siguiente = false,
    this.onEliminar,
    this.onEditar,
  });

  final int numero;
  final Pedido pedido;
  final bool siguiente;
  final VoidCallback? onEliminar;
  final VoidCallback? onEditar;

  @override
  Widget build(BuildContext context) {
    final cierre = pedido.cierre;
    final Color color;
    final String estado;
    if (cierre != null) {
      color = Colors.green;
      estado =
          'Entregado ${_hora(pedido.fechaCompletado!)} · ${resumenCierre(cierre)}';
    } else if (siguiente) {
      color = Colors.orange;
      estado = 'Siguiente · ${pedido.bidonesSolicitados} bidones';
    } else {
      color = Colors.grey;
      estado = 'Pendiente · ${pedido.bidonesSolicitados} bidones';
    }
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: color,
        foregroundColor: Colors.white,
        child: Text('$numero', style: const TextStyle(fontSize: 12)),
      ),
      title: Text(
        '${pedido.cliente} · ${pedido.direccion}'
        '${pedido.prioridad ? ' · Prioridad' : ''}',
      ),
      subtitle: Text(estado),
      trailing: onEliminar == null && onEditar == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onEditar != null)
                  IconButton(
                    tooltip: 'Editar',
                    onPressed: onEditar,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                if (onEliminar != null)
                  IconButton(
                    tooltip: 'Eliminar',
                    onPressed: onEliminar,
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
    );
  }
}
