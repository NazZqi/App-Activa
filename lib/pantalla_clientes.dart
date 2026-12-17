import 'package:flutter/material.dart';

import 'colores.dart';
import 'models/cliente.dart';
import 'models/pedido.dart';
import 'pantalla_vendedor.dart' show resumenCierre;
import 'services/pedidos_service.dart';
import 'widgets/formulario_cliente.dart';
import 'widgets/importar_clientes.dart';

/// El administrador ve, crea y corrige sus clientes, con lo que han comprado.
class PantallaClientes extends StatefulWidget {
  const PantallaClientes({
    super.key,
    required this.repositorio,
    this.drawer,
    this.actions,
  });

  final PedidosRepository repositorio;
  final Widget? drawer;
  final List<Widget>? actions;

  @override
  State<PantallaClientes> createState() => _PantallaClientesState();
}

class _PantallaClientesState extends State<PantallaClientes> {
  /// Filas que se dibujan a la vez; el buscador llega al resto.
  static const _maximoFilas = 200;

  List<Cliente> _clientes = const [];
  List<Pedido> _pedidos = const [];
  Map<String, ResumenCompras> _compras = const {};
  final _busqueda = TextEditingController();
  bool _cargando = true;
  bool _ocupado = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final clientes = await widget.repositorio.listarClientes();
      final pedidos = await widget.repositorio.listar();
      if (!mounted) return;
      setState(() {
        _clientes = clientes;
        _pedidos = pedidos;
        _compras = resumenCompras(pedidos);
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudieron cargar los clientes: $e');
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los clientes.';
      });
    }
  }

  void _avisar(String mensaje) {
    // Sin esconder el anterior, el aviso nuevo espera su turno en la cola.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje)));
  }

  /// Corre [accion] sin dejar abrir otro formulario mientras tanto.
  Future<void> _ejecutar(Future<void> Function() accion) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      await accion();
    } finally {
      _ocupado = false;
    }
  }

  Future<void> _nuevo() => _ejecutar(() async {
    final cliente = await pedirCliente(context);
    if (cliente == null || !mounted) return;
    if (_clientes.any((existente) => existente.id == cliente.id)) {
      _avisar('Ese cliente ya existe.');
      return;
    }
    try {
      await widget.repositorio.guardarClientes([cliente]);
      _avisar('Cliente guardado.');
    } catch (e) {
      debugPrint('No se pudo guardar el cliente: $e');
      _avisar('No se pudo guardar el cliente.');
    }
    await _cargar();
  });

  Future<void> _importar() => _ejecutar(() async {
    final clientes = await pedirClientesAImportar(context);
    if (clientes == null || !mounted) return;
    try {
      await widget.repositorio.guardarClientes(clientes, actualizar: true);
      _avisar('${clientes.length} clientes cargados.');
    } catch (e) {
      debugPrint('No se pudieron cargar los clientes: $e');
      _avisar('No se pudieron cargar los clientes.');
    }
    await _cargar();
  });

  Future<void> _editar(Cliente cliente) async {
    final corregido = await pedirCliente(context, actual: cliente);
    if (corregido == null || !mounted) return;
    try {
      await widget.repositorio.actualizarCliente(corregido);
      _avisar('Cliente actualizado.');
    } catch (e) {
      debugPrint('No se pudo actualizar el cliente: $e');
      _avisar('No se pudo actualizar el cliente.');
    }
    await _cargar();
  }

  Future<void> _ver(Cliente cliente) => _ejecutar(() async {
    final editar = await showDialog<bool>(
      context: context,
      builder: (_) => _DetalleCliente(
        cliente: cliente,
        compras: comprasDe(cliente, _pedidos),
      ),
    );
    if (editar == true && mounted) await _editar(cliente);
  });

  String _fecha(DateTime? fecha) {
    if (fecha == null) return '-';
    final local = fecha.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final visibles = [
      for (final cliente in _clientes)
        if (_busqueda.text.trim().isEmpty || cliente.coincide(_busqueda.text))
          cliente,
    ];
    final mostrados = visibles.take(_maximoFilas).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Clientes'),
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
      floatingActionButton: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'clientes_excel',
            onPressed: _cargando ? null : _importar,
            icon: const Icon(Icons.upload_file),
            label: const Text('Cargar desde Excel'),
          ),
          FloatingActionButton.extended(
            heroTag: 'clientes_nuevo',
            onPressed: _cargando ? null : _nuevo,
            icon: const Icon(Icons.person_add),
            label: const Text('Nuevo cliente'),
          ),
        ],
      ),
      body: Material(
        color: Theme.of(context).colorScheme.surface,
        child: _cargando
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _busqueda,
                      decoration: const InputDecoration(
                        labelText: 'Buscar por nombre, dirección o teléfono',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (visibles.length > mostrados.length)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Text(
                        'Se muestran ${mostrados.length} de ${visibles.length}. '
                        'Usa el buscador para ver el resto.',
                      ),
                    ),
                  Expanded(
                    child: mostrados.isEmpty
                        ? const Center(child: Text('No hay clientes.'))
                        : SingleChildScrollView(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                              child: DataTable(
                                showCheckboxColumn: false,
                                columns: const [
                                  DataColumn(label: Text('Cliente')),
                                  DataColumn(label: Text('Dirección')),
                                  DataColumn(label: Text('Comuna')),
                                  DataColumn(label: Text('Teléfono')),
                                  DataColumn(
                                    label: Text('Compras'),
                                    numeric: true,
                                  ),
                                  DataColumn(
                                    label: Text('Bidones'),
                                    numeric: true,
                                  ),
                                  DataColumn(
                                    label: Text('Total'),
                                    numeric: true,
                                  ),
                                  DataColumn(label: Text('Última compra')),
                                ],
                                rows: [
                                  for (final cliente in mostrados)
                                    _fila(cliente),
                                ],
                              ),
                            ),
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  DataRow _fila(Cliente cliente) {
    final compras = _compras[cliente.id] ?? const ResumenCompras();
    return DataRow(
      onSelectChanged: (_) => _ver(cliente),
      cells: [
        DataCell(Text(cliente.nombre)),
        DataCell(Text(cliente.direccion)),
        DataCell(Text(cliente.zona)),
        DataCell(Text(cliente.telefono)),
        DataCell(Text('${compras.compras}')),
        DataCell(Text('${compras.bidones}')),
        DataCell(Text(formatearPesos(compras.total))),
        DataCell(Text(_fecha(compras.ultima))),
      ],
    );
  }
}

class _DetalleCliente extends StatelessWidget {
  const _DetalleCliente({required this.cliente, required this.compras});

  final Cliente cliente;
  final List<Pedido> compras;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(cliente.nombre),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Text('${cliente.direccion}, ${cliente.zona}'),
              Text(cliente.telefono),
              if (cliente.notas.isNotEmpty) Text('Notas: ${cliente.notas}'),
              if (cliente.rut.isNotEmpty) Text('RUT: ${cliente.rut}'),
              if (cliente.razonSocial.isNotEmpty)
                Text('Razón social: ${cliente.razonSocial}'),
              if (cliente.giro.isNotEmpty) Text('Giro: ${cliente.giro}'),
              if (compras.any((p) => p.porCobrar))
                Text(
                  'Debe ${formatearPesos(compras.where((p) => p.porCobrar).fold(0, (suma, p) => suma + p.cierre!.precio))}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                'Compras (${compras.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (compras.isEmpty) const Text('Todavía no ha comprado.'),
              for (final pedido in compras)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(resumenCierre(pedido.cierre!)),
                  subtitle: Text(
                    '${_fecha(pedido)}${pedido.porCobrar ? ' · Por cobrar' : ''}',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar'),
        ),
      ],
    );
  }

  static String _fecha(Pedido pedido) {
    final fecha = (pedido.fechaCompletado ?? pedido.fechaCreacion).toLocal();
    return '${fecha.day.toString().padLeft(2, '0')}/'
        '${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';
  }
}
