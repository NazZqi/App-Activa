import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'location_service.dart' if (dart.library.js) 'location_service_web.dart';
import 'models/cliente.dart';
import 'models/pedido.dart';
import 'models/producto_inventario.dart';
import 'services/cargas_service.dart';
import 'services/pedidos_service.dart';
import 'widgets/carga_vendedor_dialog.dart';
import 'widgets/completar_pedido.dart';
import 'widgets/formulario_cliente.dart';
import 'widgets/formulario_pedido.dart';
import 'colores.dart';
import 'app_visible.dart';
import 'services/cola_offline.dart';

/// Paradas que Google Maps acepta en un enlace: 9 intermedias y el destino.
const maximoParadasGoogleMaps = 10;

/// Enlace que abre Google Maps con la ruta del vendedor, saliendo de donde
/// esta el telefono y pasando por [ruta] en su orden. [fuera] cuenta los
/// pedidos que no caben en un enlace.
({Uri enlace, int fuera}) enlaceRutaGoogleMaps(List<Pedido> ruta) {
  final enviados = ruta.take(maximoParadasGoogleMaps).map(direccionParada);
  final paradas = enviados.toList();
  return (
    enlace: Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': paradas.last,
      if (paradas.length > 1)
        'waypoints': paradas.sublist(0, paradas.length - 1).join('|'),
      'travelmode': 'driving',
    }),
    fuera: ruta.length - paradas.length,
  );
}

/// Pantalla principal del vendedor: la ruta de hoy, ordenable, con prioridad,
/// cierre de venta y alta de pedidos.
class PantallaVendedor extends StatefulWidget {
  const PantallaVendedor({
    super.key,
    required this.repositorio,
    required this.vendedorEmail,
    required this.nombre,
    this.drawer,
    this.actions,
    this.ubicar,
    this.cargas,
  });

  final PedidosRepository repositorio;

  /// Productos y carga del camion; sin indicar usa Supabase.
  final CargasRepository? cargas;
  final String vendedorEmail;
  final String nombre;
  final Widget? drawer;
  final List<Widget>? actions;

  /// Se reemplaza en las pruebas.
  final Future<UbicacionActual> Function()? ubicar;

  @override
  State<PantallaVendedor> createState() => _PantallaVendedorState();
}

class _PantallaVendedorState extends State<PantallaVendedor> {
  late final CargasRepository _cargasRepo =
      widget.cargas ?? SupabaseCargasRepository();
  List<Pedido> _ruta = [];
  List<Pedido> _completadosHoy = [];
  List<Pedido> _noEntregados = [];

  /// Cambios guardados en el telefono que esperan señal.
  int _sinEnviar = 0;
  bool _cargando = true;
  bool _guardando = false;
  String? _error;
  Timer? _refresco;
  Timer? _ubicacionPeriodica;
  bool _arrastrando = false;
  bool _abriendoFormulario = false;
  bool _ubicando = false;

  /// Vacio mientras no se sabe si se pudo compartir la posicion.
  String _avisoUbicacion = '';

  /// Numero de la ultima carga pedida; descarta respuestas atrasadas.
  int _carga = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
    _compartirUbicacion();
    // Asi aparecen los pedidos que envia el admin sin recargar a mano.
    _refresco = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_guardando && !_arrastrando && appVisible()) _cargar();
    });
    // El admin lo sigue casi en vivo mientras esta pantalla este abierta.
    _ubicacionPeriodica = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _compartirUbicacion(),
    );
  }

  @override
  void dispose() {
    _refresco?.cancel();
    _ubicacionPeriodica?.cancel();
    super.dispose();
  }

  /// El administrador arma la ruta desde donde esta el vendedor.
  Future<void> _compartirUbicacion() async {
    if (_ubicando) return;
    _ubicando = true;
    var aviso =
        'Activa la ubicacion para que tus rutas partan desde donde estas.';
    try {
      final posicion = await (widget.ubicar ?? obtenerUbicacionActual)()
          .timeout(const Duration(seconds: 20));
      aviso = 'No se pudo enviar tu ubicacion al administrador.';
      await widget.repositorio.guardarUbicacion(
        widget.vendedorEmail,
        posicion.latitude,
        posicion.longitude,
      );
      aviso = 'Compartiendo tu ubicacion con el administrador.';
    } catch (e) {
      debugPrint('No se pudo compartir la ubicacion: $e');
    }
    _ubicando = false;
    if (mounted) setState(() => _avisoUbicacion = aviso);
  }

  Future<void> _cargar() async {
    final carga = ++_carga;
    try {
      final pedidos = await widget.repositorio.listar(
        vendedorEmail: widget.vendedorEmail,
      );
      final repositorio = widget.repositorio;
      final sinEnviar = repositorio is RepositorioConCola
          ? await repositorio.pendientes()
          : 0;
      if (!mounted || carga != _carga) return;
      setState(() {
        _sinEnviar = sinEnviar;
        _ruta = ordenarRuta(pedidos);
        _completadosHoy = pedidos
            .where(
              (pedido) =>
                  pedido.completado &&
                  DateUtils.isSameDay(pedido.fechaCompletado, DateTime.now()),
            )
            .toList();
        _noEntregados = pedidos.where((pedido) => pedido.noEntregado).toList();
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudieron cargar los pedidos: $e');
      if (!mounted || carga != _carga) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los pedidos.';
      });
    }
  }

  Future<void> _abrirEnGoogleMaps() async {
    final ruta = enlaceRutaGoogleMaps(_ruta);
    if (ruta.fuera > 0) {
      _avisar(
        'Se enviaron ${_ruta.length - ruta.fuera} de ${_ruta.length} '
        'pedidos. Al completar estos, vuelve a tocar el boton para el resto.',
      );
    }
    await _abrir(ruta.enlace);
  }

  void _avisar(String mensaje) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _ejecutar(Future<void> Function() accion, String error) async {
    _carga++; // Lo que venia en camino ya esta desactualizado.
    setState(() => _guardando = true);
    try {
      await accion();
    } catch (e) {
      debugPrint('$error $e');
      if (mounted) _avisar(error);
    }
    await _cargar();
    if (mounted) setState(() => _guardando = false);
  }

  Future<void> _guardarRuta(List<Pedido> ruta) {
    final numerada = [
      for (var i = 0; i < ruta.length; i++) ruta[i].copyWith(orden: i),
    ];
    setState(() => _ruta = numerada);
    return _ejecutar(
      () => widget.repositorio.guardarOrden(numerada),
      'No se pudo guardar el orden.',
    );
  }

  Future<void> _mover(int desde, int hasta) async {
    if (_guardando || desde == hasta) return;
    if (hasta < 0 || hasta >= _ruta.length) return;
    final ruta = [..._ruta];
    ruta.insert(hasta, ruta.removeAt(desde));
    await _guardarRuta(ruta);
  }

  /// Marcar prioridad sube el pedido al inicio de la ruta.
  Future<void> _cambiarPrioridad(int indice) async {
    if (_guardando) return;
    final ruta = [..._ruta];
    final pedido = ruta.removeAt(indice);
    final prioridad = !pedido.prioridad;
    ruta.insert(prioridad ? 0 : indice, pedido.copyWith(prioridad: prioridad));
    await _guardarRuta(ruta);
  }

  Future<void> _abrirCarga() {
    return abrirCargaVendedor(
      context,
      cargas: _cargasRepo,
      pedidos: widget.repositorio,
      vendedorEmail: widget.vendedorEmail,
    );
  }

  Future<void> _completar(Pedido pedido) async {
    // Sin productos o sin la ficha del cliente igual se puede cerrar la venta.
    var productos = <ProductoInventario>[];
    String? sugerido;
    DatosFactura? datosCliente;
    try {
      productos = await _cargasRepo.listarProductos().timeout(
        const Duration(seconds: 5),
      );
      final cargas = await _cargasRepo
          .cargasDelDia(DateTime.now(), vendedorEmail: widget.vendedorEmail)
          .timeout(const Duration(seconds: 5));
      final masCargado = [...cargas]
        ..sort((a, b) => b.cargados.compareTo(a.cargados));
      if (masCargado.isNotEmpty && masCargado.first.cargados > 0) {
        sugerido = masCargado.first.productoId;
      }
    } catch (e) {
      debugPrint('No se pudieron cargar los productos: $e');
    }
    try {
      final id = Cliente.desdePedido(pedido).id;
      final cliente = (await widget.repositorio.listarClientes().timeout(
        const Duration(seconds: 5),
      )).where((item) => item.id == id).firstOrNull;
      if (cliente != null && cliente.tieneDatosFactura) {
        datosCliente = DatosFactura(
          rut: cliente.rut,
          razonSocial: cliente.razonSocial,
          giro: cliente.giro,
        );
      }
    } catch (e) {
      debugPrint('No se pudo leer la ficha del cliente: $e');
    }
    if (!mounted) return;
    final cierre = await pedirCierrePedido(
      context,
      pedido,
      productos: productos,
      productoSugeridoId: sugerido,
      datosCliente: datosCliente,
    );
    if (cierre == null || !mounted) return;
    await _ejecutar(
      () => widget.repositorio.completar(pedido, cierre),
      'No se pudo completar el pedido. Vuelve a intentarlo.',
    );
  }

  Future<void> _noEntregado(Pedido pedido) async {
    final motivo = await pedirMotivoNoEntrega(context, pedido);
    if (motivo == null || !mounted) return;
    await _ejecutar(
      () => widget.repositorio.marcarNoEntregado(pedido, motivo),
      'No se pudo guardar. Vuelve a intentarlo.',
    );
  }

  Future<void> _agregar() async {
    // Con red lenta un segundo toque abriria otro formulario.
    if (_abriendoFormulario) return;
    _abriendoFormulario = true;
    try {
      await _agregarPedido();
    } finally {
      _abriendoFormulario = false;
    }
  }

  /// Agrega un cliente a la base sin armar un pedido.
  Future<void> _nuevoCliente() async {
    if (_abriendoFormulario) return;
    _abriendoFormulario = true;
    try {
      final cliente = await pedirCliente(context);
      if (cliente == null || !mounted) return;
      // Solo quien ya recibio un pedido puede leer la base; el resto guarda a
      // ciegas y un repetido se ignora.
      try {
        final existentes = await widget.repositorio.listarClientes().timeout(
          const Duration(seconds: 5),
        );
        if (existentes.any((existente) => existente.id == cliente.id)) {
          if (mounted) _avisar('Ese cliente ya existe.');
          return;
        }
      } catch (e) {
        debugPrint('No se pudieron revisar los clientes: $e');
      }
      try {
        await widget.repositorio.guardarClientes([cliente]);
        if (mounted) _avisar('Cliente guardado.');
      } catch (e) {
        debugPrint('No se pudo guardar el cliente: $e');
        if (mounted) _avisar('No se pudo guardar el cliente.');
      }
    } finally {
      _abriendoFormulario = false;
    }
  }

  Future<void> _agregarPedido() async {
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
      vendedorEmail: widget.vendedorEmail,
      clientes: clientes,
    );
    if (pedido == null || !mounted) return;
    final ultimo = _ruta.isEmpty ? 0 : _ruta.last.orden + 1;
    final primero = _ruta.isEmpty ? 0 : _ruta.first.orden - 1;
    await _ejecutar(
      () => widget.repositorio.crear(
        pedido.copyWith(orden: pedido.prioridad ? primero : ultimo),
      ),
      'No se pudo agregar el pedido. Si eres nuevo, el primero '
      'debe enviártelo el administrador.',
    );
    try {
      await widget.repositorio.guardarClientes([Cliente.desdePedido(pedido)]);
    } catch (e) {
      debugPrint('No se pudo guardar el cliente: $e');
    }
  }

  Future<void> _abrir(Uri enlace) async {
    var abierto = false;
    try {
      abierto = await launchUrl(enlace);
    } catch (e) {
      debugPrint('No se pudo abrir $enlace: $e');
    }
    if (!abierto && mounted) _avisar('No se pudo abrir en este dispositivo.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis pedidos'),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Nuevo cliente',
            onPressed: _nuevoCliente,
            icon: const Icon(Icons.person_add_outlined),
          ),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargar,
            icon: const Icon(Icons.refresh),
          ),
          ...?widget.actions,
        ],
      ),
      drawer: widget.drawer,
      floatingActionButton: FloatingActionButton(
        tooltip: 'Agregar pedido',
        onPressed: _agregar,
        child: const Icon(Icons.add),
      ),
      body: Material(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _buildContenido(),
          ),
        ),
      ),
    );
  }

  Widget _buildContenido() {
    final texto = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hola, ${widget.nombre}', style: texto.headlineSmall),
              Text(
                'Ruta de hoy: ${_ruta.length} pendientes, '
                '${_completadosHoy.length} completados',
                style: texto.bodyMedium,
              ),
              if (_avisoUbicacion.isNotEmpty)
                Text(_avisoUbicacion, style: texto.bodySmall),
              if (_sinEnviar > 0)
                Text(
                  'Sin señal: $_sinEnviar ${_sinEnviar == 1 ? 'cambio se enviará' : 'cambios se enviarán'} '
                  'solos al volver la conexión.',
                  style: texto.bodySmall?.copyWith(color: Colors.orange[800]),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        if (_ruta.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: FilledButton.icon(
              onPressed: _abrirEnGoogleMaps,
              icon: const Icon(Icons.navigation, size: 28),
              label: const Text('Abrir ruta en Google Maps'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: OutlinedButton.icon(
            onPressed: _abrirCarga,
            icon: const Icon(Icons.local_shipping_outlined),
            label: const Text('Mi carga de hoy'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
          ),
        ),
        if (_guardando) const LinearProgressIndicator(),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
            buildDefaultDragHandles: false,
            itemCount: _ruta.length,
            onReorderItem: _mover,
            onReorderStart: (_) {
              _arrastrando = true;
              _carga++;
            },
            onReorderEnd: (_) => _arrastrando = false,
            itemBuilder: (context, i) => _buildParada(i),
            footer: _buildPie(),
          ),
        ),
      ],
    );
  }

  Widget _buildPie() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_ruta.isEmpty && _error == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No tienes pedidos pendientes.',
              textAlign: TextAlign.center,
            ),
          ),
        if (_noEntregados.isNotEmpty)
          ExpansionTile(
            title: Text('No entregados (${_noEntregados.length})'),
            subtitle: const Text('El administrador los vuelve a programar'),
            children: [
              for (final pedido in _noEntregados)
                ListTile(
                  leading: const Icon(Icons.cancel, color: Colors.orange),
                  title: Text(pedido.cliente),
                  subtitle: Text(
                    pedido.motivoNoEntrega.isEmpty
                        ? pedido.direccion
                        : '${pedido.direccion} · ${pedido.motivoNoEntrega}',
                  ),
                ),
            ],
          ),
        if (_completadosHoy.isNotEmpty)
          ExpansionTile(
            title: Text('Completados hoy (${_completadosHoy.length})'),
            children: [
              for (final pedido in _completadosHoy)
                ListTile(
                  leading: const Icon(Icons.check_circle, color: Colors.green),
                  title: Text(pedido.cliente),
                  subtitle: Text(resumenCierre(pedido.cierre!)),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildParada(int i) {
    final pedido = _ruta[i];
    final texto = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final nuevaZona =
        i == 0 || _ruta[i - 1].zona.toLowerCase() != pedido.zona.toLowerCase();

    return Column(
      key: ValueKey(pedido.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nuevaZona)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
            child: Text(pedido.zona, style: texto.titleMedium),
          ),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: pedido.prioridad ? colors.error : colors.outlineVariant,
              width: pedido.prioridad ? 2 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(radius: 14, child: Text('${i + 1}')),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(pedido.cliente, style: texto.titleMedium),
                    ),
                    IconButton(
                      tooltip: pedido.prioridad
                          ? 'Quitar prioridad'
                          : 'Marcar prioridad',
                      onPressed: () => _cambiarPrioridad(i),
                      icon: Icon(
                        pedido.prioridad ? Icons.flag : Icons.flag_outlined,
                        color: pedido.prioridad ? colors.error : null,
                      ),
                    ),
                    ReorderableDragStartListener(
                      index: i,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  ],
                ),
                if (pedido.prioridad)
                  Text(
                    'Prioridad',
                    style: texto.labelLarge?.copyWith(color: colors.error),
                  ),
                Text(pedido.direccion),
                Text(
                  '${pedido.bidonesSolicitados} bidones · ${pedido.telefono}',
                ),
                if (pedido.notas.isNotEmpty)
                  Text(pedido.notas, style: texto.bodySmall),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Llamar',
                      onPressed: () =>
                          _abrir(Uri(scheme: 'tel', path: pedido.telefono)),
                      icon: const Icon(Icons.phone),
                    ),
                    IconButton(
                      tooltip: 'Ver en el mapa',
                      onPressed: () => _abrir(
                        Uri.https('www.google.com', '/maps/search/', {
                          'api': '1',
                          'query': '${pedido.direccion}, ${pedido.zona}',
                        }),
                      ),
                      icon: const Icon(Icons.map_outlined),
                    ),
                    IconButton(
                      tooltip: 'Subir',
                      onPressed: i == 0 ? null : () => _mover(i, i - 1),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    IconButton(
                      tooltip: 'Bajar',
                      onPressed: i == _ruta.length - 1
                          ? null
                          : () => _mover(i, i + 1),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _guardando ? null : () => _noEntregado(pedido),
                      child: const Text('No entregado'),
                    ),
                    FilledButton(
                      onPressed: _guardando ? null : () => _completar(pedido),
                      child: const Text('Completar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Motivos tipicos para no tener que escribirlos en la calle.
const motivosNoEntrega = [
  'Cliente ausente',
  'Direccion incorrecta',
  'Cliente rechazo el pedido',
  'Sin acceso al lugar',
];

/// Pide por que no se pudo entregar; nulo si se cancela.
Future<String?> pedirMotivoNoEntrega(BuildContext context, Pedido pedido) {
  final otro = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (contexto) => AlertDialog(
      title: Text('No se entrego a ${pedido.cliente}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final motivo in motivosNoEntrega)
            OutlinedButton(
              onPressed: () => Navigator.pop(contexto, motivo),
              child: Text(motivo),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: otro,
            decoration: const InputDecoration(labelText: 'Otro motivo'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(contexto),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(contexto, otro.text.trim()),
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
}

String resumenCierre(CierrePedido cierre) {
  final entregado = cierre.productos.isEmpty
      ? '${cierre.bidones} bidones'
      : cierre.productos
            .map((linea) => '${linea.cantidad} × ${linea.nombre}')
            .join(', ');
  return '$entregado · ${formatearPesos(cierre.precio)} · '
      '${cierre.documento.etiqueta} · ${cierre.formaPago.etiqueta}';
}
