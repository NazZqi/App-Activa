import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/carga_vendedor.dart';
import '../models/producto_inventario.dart';
import '../services/cargas_service.dart';
import '../services/supabase_rest_service.dart';
import '../services/pedidos_service.dart';

/// Un vendedor que el administrador puede elegir.
typedef VendedorElegible = ({String correo, String nombre});

/// La carga del camion de hoy: lo que el vendedor se lleva, por producto.
/// Cargados, retornados y danados se anotan a mano; entregados sale solo de
/// las ventas que cierra, y "le quedan" de la resta.
///
/// El vendedor pasa su [vendedorEmail]; el administrador pasa [vendedores] y
/// elige uno (o llega con [vendedorEmail] ya elegido).
Future<bool?> abrirCargaVendedor(
  BuildContext context, {
  required CargasRepository cargas,
  required PedidosRepository pedidos,
  String? vendedorEmail,
  Future<List<VendedorElegible>> Function()? vendedores,
  DateTime Function()? ahora,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _CargaVendedorDialog(
      cargas: cargas,
      pedidos: pedidos,
      vendedorEmail: vendedorEmail,
      vendedores: vendedores,
      ahora: ahora ?? DateTime.now,
    ),
  );
}

class _Cantidades {
  final cargados = TextEditingController();
  final retornados = TextEditingController();
  final danados = TextEditingController();

  int _valor(TextEditingController controller) =>
      int.tryParse(controller.text.trim()) ?? 0;

  int get cargadosValor => _valor(cargados);
  int get retornadosValor => _valor(retornados);
  int get danadosValor => _valor(danados);

  void dispose() {
    cargados.dispose();
    retornados.dispose();
    danados.dispose();
  }
}

class _CargaVendedorDialog extends StatefulWidget {
  const _CargaVendedorDialog({
    required this.cargas,
    required this.pedidos,
    required this.vendedorEmail,
    required this.vendedores,
    required this.ahora,
  });

  final CargasRepository cargas;
  final PedidosRepository pedidos;
  final String? vendedorEmail;
  final Future<List<VendedorElegible>> Function()? vendedores;
  final DateTime Function() ahora;

  @override
  State<_CargaVendedorDialog> createState() => _CargaVendedorDialogState();
}

class _CargaVendedorDialogState extends State<_CargaVendedorDialog> {
  List<VendedorElegible> _vendedores = [];
  String? _vendedor;
  List<ProductoInventario> _productos = [];
  final Map<String, _Cantidades> _cantidades = {};
  Map<String, int> _entregados = {};
  Set<String> _guardadas = {};
  bool _cargando = false;
  bool _guardando = false;
  String? _error;

  /// Numero de la ultima lectura; descarta respuestas atrasadas.
  int _lectura = 0;

  bool get _eligeVendedor => widget.vendedores != null;

  @override
  void initState() {
    super.initState();
    _vendedor = widget.vendedorEmail?.toLowerCase().trim();
    if (_eligeVendedor) _cargarVendedores();
    if (_vendedor != null) _cargarDatos();
  }

  @override
  void dispose() {
    for (final cantidades in _cantidades.values) {
      cantidades.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarVendedores() async {
    try {
      final lista = await widget.vendedores!();
      if (mounted) setState(() => _vendedores = lista);
    } catch (e) {
      debugPrint('No se pudieron cargar los vendedores: $e');
      if (mounted) {
        setState(() => _error = 'No se pudo cargar la lista de vendedores.');
      }
    }
  }

  Future<void> _cargarDatos() async {
    final correo = _vendedor;
    if (correo == null) return;
    final lectura = ++_lectura;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final dia = widget.ahora();
      final productos = await widget.cargas.listarProductos();
      final cargas = await widget.cargas.cargasDelDia(
        dia,
        vendedorEmail: correo,
      );
      final pedidos = await widget.pedidos.listar(vendedorEmail: correo);
      if (!mounted || lectura != _lectura) return;

      final resumen = resumenCarga(cargas, pedidos, dia);
      for (final cantidades in _cantidades.values) {
        cantidades.dispose();
      }
      _cantidades.clear();
      for (final producto in productos) {
        final carga = cargas
            .where((item) => item.productoId == producto.id)
            .firstOrNull;
        final cantidades = _Cantidades();
        if (carga != null) {
          cantidades.cargados.text = carga.cargados == 0
              ? ''
              : '${carga.cargados}';
          cantidades.retornados.text = carga.retornados == 0
              ? ''
              : '${carga.retornados}';
          cantidades.danados.text = carga.danados == 0
              ? ''
              : '${carga.danados}';
        }
        _cantidades[producto.id] = cantidades;
      }
      setState(() {
        _productos = productos;
        _entregados = {
          for (final fila in resumen) fila.productoId: fila.entregados,
        };
        _guardadas = {for (final carga in cargas) carga.productoId};
        _cargando = false;
      });
    } catch (e) {
      debugPrint('No se pudo cargar la carga del camion: $e');
      if (!mounted || lectura != _lectura) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudo cargar la información.';
      });
    }
  }

  Future<void> _guardar() async {
    final correo = _vendedor;
    if (correo == null || _guardando) return;
    final dia = widget.ahora();
    final cargas = [
      for (final producto in _productos)
        if (_cantidades[producto.id] case final cantidades?)
          if (_guardadas.contains(producto.id) ||
              cantidades.cargadosValor != 0 ||
              cantidades.retornadosValor != 0 ||
              cantidades.danadosValor != 0)
            CargaVendedor(
              vendedorEmail: correo,
              fecha: dia,
              productoId: producto.id,
              productoNombre: producto.nombre,
              cargados: cantidades.cargadosValor,
              retornados: cantidades.retornadosValor,
              danados: cantidades.danadosValor,
            ),
    ];
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.cargas.guardarCargas(cargas);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('No se pudo guardar la carga: $e');
      if (mounted) {
        setState(() {
          _guardando = false;
          // La base explica si no alcanza el stock de bodega.
          final detalle = e is SupabaseRestException
              ? mensajeDeError(e.body)
              : null;
          _error =
              detalle ?? 'No se pudo guardar la carga. Vuelve a intentarlo.';
        });
      }
    }
  }

  Widget _campo(String etiqueta, TextEditingController controller) {
    return Expanded(
      child: TextField(
        controller: controller,
        enabled: !_guardando,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: etiqueta,
          isDense: true,
          hintText: '0',
        ),
      ),
    );
  }

  Widget _producto(ProductoInventario producto) {
    final cantidades = _cantidades[producto.id]!;
    final entregados = _entregados[producto.id] ?? 0;
    final quedan =
        cantidades.cargadosValor - entregados - cantidades.danadosValor;
    final texto = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(producto.nombre, style: texto.titleSmall),
            Row(
              spacing: 8,
              children: [
                _campo('Cargados', cantidades.cargados),
                _campo('Retornados', cantidades.retornados),
                _campo('Dañados', cantidades.danados),
              ],
            ),
            Text(
              'Entregados hoy: $entregados · Le quedan: $quedan',
              style: texto.bodyMedium?.copyWith(
                color: quedan < 0 ? Theme.of(context).colorScheme.error : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenido() {
    final sinDetalle = _entregados[productoSinDetalle] ?? 0;
    if (_vendedor == null) {
      return const Text('Elige un vendedor para ver o anotar su carga.');
    }
    if (_cargando) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_productos.isEmpty) {
      return Text(
        _error == null
            ? 'El administrador aún no creó productos en Inventario.'
            : '',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final producto in _productos) _producto(producto),
        if (sinDetalle > 0)
          Text(
            '$sinDetalle entregados hoy sin producto registrado.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final nombreVendedor = _vendedores
        .where((item) => item.correo == _vendedor)
        .map((item) => item.nombre)
        .firstOrNull;
    return AlertDialog(
      title: Text(
        _eligeVendedor ? 'Carga de un vendedor · hoy' : 'Mi carga de hoy',
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (_eligeVendedor)
                DropdownMenu<String>(
                  // Cambia al leer la lista: asi muestra el nombre elegido.
                  key: ValueKey('${_vendedores.length}-$_vendedor'),
                  initialSelection: _vendedor,
                  label: const Text('Vendedor'),
                  expandedInsets: EdgeInsets.zero,
                  enableFilter: true,
                  requestFocusOnTap: true,
                  enabled: !_guardando,
                  helperText: nombreVendedor == null
                      ? 'Escribe para buscar entre los registrados'
                      : null,
                  dropdownMenuEntries: [
                    for (final vendedor in _vendedores)
                      DropdownMenuEntry(
                        value: vendedor.correo,
                        label: vendedor.nombre,
                        labelWidget: Text(vendedor.nombre),
                      ),
                  ],
                  onSelected: (correo) {
                    if (correo == null || correo == _vendedor) return;
                    setState(() => _vendedor = correo);
                    _cargarDatos();
                  },
                ),
              _contenido(),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _guardando || _cargando || _productos.isEmpty
              ? null
              : _guardar,
          icon: const Icon(Icons.save_outlined),
          label: const Text('Guardar carga'),
        ),
      ],
    );
  }
}
