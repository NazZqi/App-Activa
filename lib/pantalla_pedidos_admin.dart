import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'descarga_archivo.dart' if (dart.library.js) 'descarga_archivo_web.dart';
import 'directions_service.dart';
import 'models/cliente.dart';
import 'models/facturas.dart';
import 'models/pedido.dart';
import 'pantalla_vendedor.dart' show resumenCierre;
import 'services/pedidos_service.dart';
import 'widgets/facturas_admin.dart';
import 'widgets/formulario_pedido.dart';
import 'widgets/importar_clientes.dart';
import 'widgets/repartidores_en_ruta.dart';
import 'colores.dart';
import 'app_visible.dart';

/// El administrador registra pedidos, los envia a un vendedor y sigue a cada
/// repartidor: donde va, que entrego y que le falta.
class PantallaPedidosAdmin extends StatefulWidget {
  const PantallaPedidosAdmin({
    super.key,
    required this.repositorio,
    required this.cargarVendedores,
    this.drawer,
    this.actions,
    this.ubicar,
    this.ahora,
    this.descargar,
    this.rutas,
  });

  final PedidosRepository repositorio;

  /// Calcula la ruta de cada repartidor; por defecto, OpenStreetMap. Se
  /// reemplaza en las pruebas.
  final RutasOsm? rutas;

  /// Cada vendedor trae al menos `correo` y `nombre`.
  final Future<List<Map<String, String>>> Function() cargarVendedores;
  final Widget? drawer;
  final List<Widget>? actions;

  /// Coordenadas de una direccion; por defecto, Nominatim. Se reemplaza en
  /// las pruebas.
  final Future<LatLng?> Function(String direccion)? ubicar;
  final DateTime Function()? ahora;

  /// Guarda un archivo en el equipo; se reemplaza en las pruebas.
  final Future<bool> Function(String nombre, String contenido)? descargar;

  @override
  State<PantallaPedidosAdmin> createState() => _PantallaPedidosAdminState();
}

class _PantallaPedidosAdminState extends State<PantallaPedidosAdmin> {
  List<Pedido> _pedidos = [];
  List<Map<String, String>> _vendedores = [];
  Map<String, Ubicacion> _ubicaciones = {};
  bool _cargando = true;
  bool _consultando = false;

  /// Se pidio recargar mientras habia una consulta en curso.
  bool _recargarDespues = false;
  String? _error;
  bool _abriendoFormulario = false;
  Timer? _refresco;
  RutasOsm? _rutas;

  /// La ruta admite como maximo estas paradas.
  static const _maximoParadas = 25;

  /// Ruta calculada que espera confirmacion y el repartidor del que se
  /// esta calculando una.
  PropuestaRuta? _propuesta;
  String? _optimizando;
  String _progreso = '';

  DateTime get _ahora => widget.ahora?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _cargar(releerVendedores: true);
    // Seguimiento casi en vivo; la lista de vendedores casi no cambia.
    _refresco = Timer.periodic(const Duration(seconds: 10), (_) {
      if (appVisible()) _cargar();
    });
  }

  @override
  void dispose() {
    _refresco?.cancel();
    super.dispose();
  }

  Future<LatLng?> _ubicar(String direccion) {
    final ubicar = widget.ubicar;
    if (ubicar != null) return ubicar(direccion);
    return (_rutas ??= RutasOsm()).ubicar(direccion);
  }

  Future<void> _cargar({bool releerVendedores = false}) async {
    if (_consultando) {
      _recargarDespues = true;
      return;
    }
    _consultando = true;
    try {
      if (releerVendedores || _vendedores.isEmpty) {
        _vendedores = await widget.cargarVendedores();
      }
      final pedidos = await widget.repositorio.listar();
      final correos = {
        for (final v in _vendedores) v['correo']?.toLowerCase().trim() ?? '',
        for (final p in pedidos) p.vendedorEmail.toLowerCase().trim(),
      }..remove('');
      var ubicaciones = _ubicaciones;
      try {
        ubicaciones = await widget.repositorio.ubicaciones([...correos]);
      } catch (e) {
        // Sin ubicaciones igual se ven los pedidos.
        debugPrint('No se pudieron cargar las ubicaciones: $e');
      }
      if (!mounted) return;
      setState(() {
        _pedidos = pedidos;
        _ubicaciones = ubicaciones;
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudieron cargar los pedidos: $e');
      if (!mounted) return;
      setState(() {
        _cargando = false;
        // Un fallo al refrescar no borra lo que ya se ve.
        if (_pedidos.isEmpty) _error = 'No se pudieron cargar los pedidos.';
      });
    } finally {
      _consultando = false;
      if (_recargarDespues && mounted) {
        _recargarDespues = false;
        unawaited(_cargar());
      }
    }
  }

  void _avisar(String mensaje) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  /// Ordena los pendientes de un repartidor por el menor recorrido y deja la
  /// ruta en el mapa hasta que el administrador la envie o la descarte.
  Future<void> _optimizar(AvanceRepartidor avance) async {
    if (_optimizando != null) return;
    final pendientes = avance.pendientes;
    if (pendientes.length < 2) return;
    // Los prioritarios entran primero si no caben todos.
    final elegidos = [
      ...pendientes.where((p) => p.prioridad),
      ...pendientes.where((p) => !p.prioridad),
    ].take(_maximoParadas).toList();
    final propios = _pedidos
        .where((p) => p.vendedorEmail.toLowerCase().trim() == avance.correo)
        .toList();
    final partida = puntoDePartida(propios, avance.gps, _ahora);
    setState(() {
      _optimizando = avance.correo;
      _progreso = '';
      _propuesta = null;
    });
    try {
      final ruta = await (widget.rutas ?? (_rutas ??= RutasOsm())).calcular(
        origen: partida.origen,
        paradas: [for (final pedido in elegidos) direccionParada(pedido)],
        alBuscar: (actual, total) {
          if (!mounted) return;
          setState(
            () => _progreso = 'Buscando direcciones ($actual de $total)...',
          );
        },
      );
      if (!mounted) return;
      setState(() {
        _propuesta = PropuestaRuta(
          correo: avance.correo,
          origen: partida.origen,
          motivo: partida.motivo,
          ruta: ruta,
          paradas: [for (final i in ruta.orden) elegidos[i]],
          omitidos: pendientes.length - elegidos.length,
        );
      });
    } catch (e) {
      debugPrint('No se pudo calcular la ruta: $e');
      if (mounted) {
        _avisar(
          e is ErrorRuta
              ? e.mensaje
              : 'No se pudo calcular la ruta. Revisa la conexion e intenta '
                    'de nuevo.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _optimizando = null;
          _progreso = '';
        });
      }
    }
  }

  /// Deja la lista del vendedor en el orden de la ruta calculada.
  Future<void> _enviarOrden() async {
    final propuesta = _propuesta;
    if (propuesta == null) return;
    final ids = propuesta.ids;
    try {
      // Se relee: el vendedor pudo cerrar o agregar pedidos mientras tanto.
      final vigentes = ordenarRuta(
        await widget.repositorio.listar(vendedorEmail: propuesta.correo),
      );
      final ruta = aplicarOrdenRuta(vigentes, ids);
      await widget.repositorio.guardarOrden(ruta);
      if (!mounted) return;
      final fuera = ruta.where((p) => !ids.contains(p.id)).length;
      setState(() => _propuesta = null);
      _avisar(
        'Orden enviado a ${_nombreVendedor(propuesta.correo)}.'
        '${fuera == 0 ? '' : ' Fuera de la ruta, al final: $fuera.'}',
      );
      await _cargar();
    } catch (e) {
      debugPrint('No se pudo guardar el orden: $e');
      if (mounted) _avisar('No se pudo guardar el orden.');
    }
  }

  Future<void> _nuevo() async {
    // Con red lenta un segundo toque abriria otro formulario.
    if (_abriendoFormulario) return;
    _abriendoFormulario = true;
    try {
      await _nuevoPedido();
    } finally {
      _abriendoFormulario = false;
    }
  }

  Future<void> _nuevoPedido() async {
    if (_vendedores.isEmpty) {
      _avisar('Primero registra un repartidor.');
      return;
    }
    var clientes = <Cliente>[];
    try {
      clientes = await widget.repositorio.listarClientes().timeout(
        const Duration(seconds: 5),
      );
    } catch (e) {
      // Sin la lista igual se puede digitar el pedido.
      debugPrint('No se pudieron cargar los clientes: $e');
    }
    if (!mounted) return;
    final pedido = await pedirPedidoNuevo(
      context,
      vendedores: _vendedores,
      clientes: clientes,
    );
    if (pedido == null || !mounted) return;
    try {
      // Va al final de la ruta del vendedor, o al inicio si es prioritario.
      final ruta = ordenarRuta(
        await widget.repositorio.listar(vendedorEmail: pedido.vendedorEmail),
      );
      var orden = 0;
      if (ruta.isNotEmpty) {
        orden = pedido.prioridad ? ruta.first.orden - 1 : ruta.last.orden + 1;
      }
      await widget.repositorio.crear(pedido.copyWith(orden: orden));
      if (mounted) _avisar('Pedido enviado al vendedor.');
    } catch (e) {
      debugPrint('No se pudo registrar el pedido: $e');
      if (mounted) _avisar('No se pudo registrar el pedido.');
    }
    try {
      await widget.repositorio.guardarClientes([
        Cliente.desdePedido(pedido),
      ], actualizar: true);
    } catch (e) {
      debugPrint('No se pudo guardar el cliente: $e');
    }
    await _cargar();
  }

  Future<void> _editar(Pedido pedido) async {
    final editado = await pedirPedidoNuevo(
      context,
      vendedores: _vendedores,
      inicial: pedido,
    );
    if (editado == null || !mounted) return;
    var cambio = editado;
    // Reasignado: va al final de la ruta del nuevo vendedor.
    if (editado.vendedorEmail.toLowerCase().trim() !=
        pedido.vendedorEmail.toLowerCase().trim()) {
      final ruta = ordenarRuta(
        _pedidos.where(
          (p) =>
              p.vendedorEmail.toLowerCase().trim() ==
              editado.vendedorEmail.toLowerCase().trim(),
        ),
      );
      cambio = editado.copyWith(orden: ruta.isEmpty ? 0 : ruta.last.orden + 1);
    }
    try {
      await widget.repositorio.actualizarPedido(cambio);
      if (mounted) _avisar('Pedido actualizado.');
    } catch (e) {
      debugPrint('No se pudo actualizar el pedido: $e');
      if (mounted) _avisar('No se pudo actualizar el pedido.');
    }
    await _cargar();
  }

  Future<void> _reprogramar(Pedido pedido) async {
    try {
      await widget.repositorio.reprogramar(pedido);
      if (mounted) _avisar('${pedido.cliente} volvio a la ruta.');
    } catch (e) {
      debugPrint('No se pudo reprogramar: $e');
      if (mounted) _avisar('No se pudo reprogramar el pedido.');
    }
    await _cargar();
  }

  Future<void> _marcarPagado(Pedido pedido, bool pagado) async {
    try {
      await widget.repositorio.marcarPagado(pedido, pagado);
    } catch (e) {
      debugPrint('No se pudo registrar el cobro: $e');
      if (mounted) _avisar('No se pudo registrar el cobro.');
    }
    await _cargar();
  }

  Future<void> _importarClientes() async {
    final clientes = await pedirClientesAImportar(context);
    if (clientes == null || !mounted) return;
    try {
      await widget.repositorio.guardarClientes(clientes, actualizar: true);
      if (mounted) _avisar('${clientes.length} clientes cargados.');
    } catch (e) {
      debugPrint('No se pudieron cargar los clientes: $e');
      if (mounted) _avisar('No se pudieron cargar los clientes.');
    }
  }

  Future<void> _eliminar(Pedido pedido) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar pedido'),
        content: Text('¿Eliminar el pedido de ${pedido.cliente}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;
    try {
      await widget.repositorio.eliminar(pedido.id);
    } catch (e) {
      debugPrint('No se pudo eliminar el pedido: $e');
      if (mounted) {
        _avisar('No se eliminó: puede que el pedido ya esté completado.');
      }
    }
    await _cargar();
  }

  /// Marca la factura como emitida y, si el cliente no tenia sus datos de
  /// factura, se los guarda con los que anoto el vendedor.
  Future<void> _marcarFacturada(Pedido pedido, bool facturada) async {
    try {
      await widget.repositorio.marcarFacturada(pedido, facturada);
    } catch (e) {
      debugPrint('No se pudo marcar la factura: $e');
      if (mounted) _avisar('No se pudo actualizar la factura.');
      return;
    }
    final datos = pedido.cierre?.factura;
    if (facturada && datos != null) {
      try {
        final id = Cliente.desdePedido(pedido).id;
        final cliente = (await widget.repositorio.listarClientes())
            .where((item) => item.id == id)
            .firstOrNull;
        if (cliente != null && !cliente.tieneDatosFactura) {
          await widget.repositorio.actualizarCliente(
            cliente.conDatosFactura(datos),
          );
        }
      } catch (e) {
        debugPrint('No se pudieron guardar los datos de factura: $e');
      }
    }
    await _cargar();
  }

  Future<void> _exportarFacturas(List<Pedido> facturas) async {
    final contenido = csvFacturas(facturas, _nombreVendedor);
    final hoy = _ahora;
    String dos(int n) => n.toString().padLeft(2, '0');
    final nombre = 'facturas_${hoy.year}-${dos(hoy.month)}-${dos(hoy.day)}.csv';
    bool guardado;
    try {
      guardado = await (widget.descargar ?? descargarArchivo)(
        nombre,
        contenido,
      );
    } catch (e) {
      debugPrint('No se pudo descargar el archivo: $e');
      guardado = false;
    }
    if (!mounted) return;
    _avisar(
      guardado
          ? 'Se descargó $nombre.'
          : 'La descarga solo funciona desde el navegador.',
    );
  }

  String _nombreVendedor(String email) {
    email = email.toLowerCase().trim();
    for (final vendedor in _vendedores) {
      if (vendedor['correo']?.toLowerCase().trim() == email) {
        return vendedor['nombre'] ?? email;
      }
    }
    return email;
  }

  @override
  Widget build(BuildContext context) {
    final completados = _pedidos.where((p) => p.completado).toList();
    final noEntregados = _pedidos.where((p) => p.noEntregado).toList();
    final porCobrar = _pedidos.where((p) => p.porCobrar).toList()
      ..sort((a, b) => a.fechaCompletado!.compareTo(b.fechaCompletado!));
    final boletas = boletasDe(completados);
    final facturas = facturasDe(completados);
    final avances = avancePorRepartidor(
      vendedores: _vendedores,
      pedidos: _pedidos,
      ubicaciones: _ubicaciones,
      ahora: _ahora,
    );

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pedidos y repartidores'),
          backgroundColor: azulActiva,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'Cargar clientes',
              onPressed: _importarClientes,
              icon: const Icon(Icons.group_add_outlined),
            ),
            IconButton(
              tooltip: 'Actualizar',
              onPressed: () => _cargar(releerVendedores: true),
              icon: const Icon(Icons.refresh),
            ),
            ...?widget.actions,
          ],
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              const Tab(text: 'En ruta'),
              Tab(text: 'Entregas fallidas (${noEntregados.length})'),
              Tab(text: 'Fiado por cobrar (${porCobrar.length})'),
              Tab(text: 'Boletas (${boletas.length})'),
              Tab(text: 'Facturas (${facturas.length})'),
            ],
          ),
        ),
        drawer: widget.drawer,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _cargando ? null : _nuevo,
          icon: const Icon(Icons.add),
          label: const Text('Nuevo pedido'),
        ),
        body: Material(
          color: Theme.of(context).colorScheme.surface,
          child: _cargando
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(child: Text(_error!))
              : TabBarView(
                  // El mapa se arrastra; deslizar no debe cambiar de pestaña.
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    RepartidoresEnRuta(
                      avances: avances,
                      ubicar: _ubicar,
                      onEliminar: _eliminar,
                      onEditar: _editar,
                      ahora: widget.ahora,
                      propuesta: _propuesta,
                      optimizando: _optimizando,
                      progreso: _progreso,
                      onOptimizar: _optimizar,
                      onEnviarOrden: _enviarOrden,
                      onDescartarRuta: () => setState(() => _propuesta = null),
                    ),
                    _ancho(_listaNoEntregados(noEntregados)),
                    _ancho(_listaPorCobrar(porCobrar)),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: _lista(boletas),
                      ),
                    ),
                    FacturasAdmin(
                      facturas: facturas,
                      nombreVendedor: _nombreVendedor,
                      onMarcar: _marcarFacturada,
                      onExportar: _exportarFacturas,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _ancho(Widget hijo) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: hijo,
    ),
  );

  Widget _vacio(String titulo, String ayuda) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(titulo, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              ayuda,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _listaNoEntregados(List<Pedido> pedidos) {
    if (pedidos.isEmpty) {
      return _vacio(
        'No hay entregas fallidas.',
        'Aquí aparecen los pedidos que el vendedor marcó como '
            '«No entregado». Los pendientes están en En ruta.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        for (final pedido in pedidos)
          Card(
            child: ListTile(
              leading: const Icon(Icons.cancel, color: Colors.orange),
              title: Text('${pedido.cliente} · ${pedido.zona}'),
              subtitle: Text(
                '${pedido.direccion} · ${pedido.telefono}\n'
                '${_nombreVendedor(pedido.vendedorEmail)} · '
                '${pedido.motivoNoEntrega.isEmpty ? 'Sin motivo' : pedido.motivoNoEntrega}',
              ),
              isThreeLine: true,
              trailing: Wrap(
                children: [
                  IconButton(
                    tooltip: 'Volver a la ruta',
                    onPressed: () => _reprogramar(pedido),
                    icon: const Icon(Icons.replay),
                  ),
                  IconButton(
                    tooltip: 'Editar',
                    onPressed: () => _editar(pedido),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Eliminar',
                    onPressed: () => _eliminar(pedido),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _listaPorCobrar(List<Pedido> pedidos) {
    if (pedidos.isEmpty) {
      return _vacio(
        'No hay ventas fiadas por cobrar.',
        'Aquí aparecen las ventas cerradas con pago «Por cobrar» hasta que '
            'las marques como cobradas.',
      );
    }
    final total = pedidos.fold(0, (suma, p) => suma + p.cierre!.precio);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Total por cobrar: ${formatearPesos(total)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final pedido in pedidos)
          Card(
            child: ListTile(
              title: Text(
                '${pedido.cliente} · ${formatearPesos(pedido.cierre!.precio)}',
              ),
              subtitle: Text(
                '${pedido.direccion} · ${pedido.telefono}\n'
                'Entregado ${_fechaCorta(pedido.fechaCompletado!)} por '
                '${_nombreVendedor(pedido.vendedorEmail)}',
              ),
              isThreeLine: true,
              trailing: FilledButton.tonal(
                onPressed: () => _marcarPagado(pedido, true),
                child: const Text('Cobrado'),
              ),
            ),
          ),
      ],
    );
  }

  static String _fechaCorta(DateTime fecha) {
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(fecha.day)}/${dos(fecha.month)}';
  }

  Widget _lista(List<Pedido> pedidos) {
    if (pedidos.isEmpty) {
      return const Center(child: Text('No hay boletas.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      itemCount: pedidos.length,
      itemBuilder: (context, i) {
        final pedido = pedidos[i];
        final cierre = pedido.cierre;
        return Card(
          child: ListTile(
            title: Text(
              '${pedido.cliente} · ${pedido.zona}'
              '${pedido.prioridad ? ' · Prioridad' : ''}',
            ),
            subtitle: Text(
              '${pedido.direccion} · ${pedido.telefono}\n'
              '${_nombreVendedor(pedido.vendedorEmail)} · '
              '${cierre == null ? '${pedido.bidonesSolicitados} bidones' : resumenCierre(cierre)}',
            ),
            isThreeLine: true,
            trailing: cierre != null
                ? null
                : IconButton(
                    tooltip: 'Eliminar',
                    onPressed: () => _eliminar(pedido),
                    icon: const Icon(Icons.delete_outline),
                  ),
          ),
        );
      },
    );
  }
}
