import 'package:flutter/material.dart';

import 'models/cliente.dart';
import 'models/pedido.dart';
import 'pantalla_vendedor.dart' show resumenCierre;
import 'services/pedidos_service.dart';
import 'widgets/formulario_pedido.dart';
import 'widgets/importar_clientes.dart';
import 'colores.dart';

/// El administrador registra pedidos, los envia a un vendedor y ve su cierre.
class PantallaPedidosAdmin extends StatefulWidget {
  const PantallaPedidosAdmin({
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
  State<PantallaPedidosAdmin> createState() => _PantallaPedidosAdminState();
}

class _PantallaPedidosAdminState extends State<PantallaPedidosAdmin> {
  List<Pedido> _pedidos = [];
  List<Map<String, String>> _vendedores = [];
  bool _cargando = true;
  String? _error;
  bool _abriendoFormulario = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final vendedores = await widget.cargarVendedores();
      final pedidos = await widget.repositorio.listar();
      if (!mounted) return;
      setState(() {
        _vendedores = vendedores;
        _pedidos = pedidos;
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudieron cargar los pedidos: $e');
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los pedidos.';
      });
    }
  }

  void _avisar(String mensaje) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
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

  String _nombreVendedor(String email) {
    for (final vendedor in _vendedores) {
      if (vendedor['correo']?.toLowerCase() == email) {
        return vendedor['nombre'] ?? email;
      }
    }
    return email;
  }

  @override
  Widget build(BuildContext context) {
    final pendientes = _pedidos.where((p) => !p.completado).toList();
    final completados = _pedidos.where((p) => p.completado).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pedidos'),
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
              onPressed: _cargar,
              icon: const Icon(Icons.refresh),
            ),
            ...?widget.actions,
          ],
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Pendientes (${pendientes.length})'),
              Tab(text: 'Completados (${completados.length})'),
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
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: _cargando
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(child: Text(_error!))
                  : TabBarView(
                      children: [_lista(pendientes), _lista(completados)],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lista(List<Pedido> pedidos) {
    if (pedidos.isEmpty) {
      return const Center(child: Text('No hay pedidos.'));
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
