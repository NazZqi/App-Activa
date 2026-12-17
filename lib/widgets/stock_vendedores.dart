import 'dart:async';

import 'package:flutter/material.dart';

import '../models/carga_vendedor.dart';
import '../services/cargas_service.dart';
import '../services/pedidos_service.dart';
import 'carga_vendedor_dialog.dart';
import '../app_visible.dart';

/// Resumen del dia de cada vendedor: lo que cargo, lo que lleva entregado y
/// lo que le queda en el camion. Tocar uno abre su carga.
class StockVendedores extends StatefulWidget {
  const StockVendedores({
    super.key,
    required this.cargas,
    required this.pedidos,
    required this.vendedores,
    this.version = 0,
    this.ahora,
    this.cada = const Duration(seconds: 30),
  });

  final CargasRepository cargas;
  final PedidosRepository pedidos;
  final Future<List<VendedorElegible>> Function() vendedores;

  /// Al cambiar vuelve a leer los datos.
  final int version;
  final DateTime Function()? ahora;

  /// Cada cuanto se releen las entregas; se reemplaza en las pruebas.
  final Duration cada;

  @override
  State<StockVendedores> createState() => _StockVendedoresState();
}

class _ResumenVendedor {
  const _ResumenVendedor(this.correo, this.nombre, this.filas);

  final String correo;
  final String nombre;
  final List<FilaCarga> filas;

  int get quedan => filas.fold(0, (total, fila) => total + fila.quedan);
}

class _StockVendedoresState extends State<StockVendedores> {
  List<_ResumenVendedor>? _resumen;
  String? _error;
  Timer? _refresco;
  int _lectura = 0;

  DateTime get _hoy => (widget.ahora ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _cargar();
    _refresco = Timer.periodic(widget.cada, (_) {
      if (appVisible()) _cargar();
    });
  }

  @override
  void didUpdateWidget(StockVendedores anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.version != widget.version) _cargar();
  }

  @override
  void dispose() {
    _refresco?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    final lectura = ++_lectura;
    try {
      final dia = _hoy;
      final cargas = await widget.cargas.cargasDelDia(dia);
      final pedidos = await widget.pedidos.listar();
      var nombres = <String, String>{};
      try {
        nombres = {
          for (final vendedor in await widget.vendedores())
            vendedor.correo: vendedor.nombre,
        };
      } catch (e) {
        debugPrint('No se pudieron leer los nombres de los vendedores: $e');
      }
      if (!mounted || lectura != _lectura) return;

      final correos = <String>{
        for (final carga in cargas) carga.vendedorEmail.toLowerCase().trim(),
      };
      final resumen = <_ResumenVendedor>[];
      for (final correo in correos) {
        final filas = resumenCarga(
          cargas.where(
            (carga) => carga.vendedorEmail.toLowerCase().trim() == correo,
          ),
          pedidos.where(
            (pedido) => pedido.vendedorEmail.toLowerCase().trim() == correo,
          ),
          dia,
        );
        resumen.add(_ResumenVendedor(correo, nombres[correo] ?? correo, filas));
      }
      resumen.sort(
        (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()),
      );
      setState(() {
        _resumen = resumen;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudo cargar el stock de los vendedores: $e');
      if (!mounted || lectura != _lectura) return;
      setState(() => _error = 'No se pudo cargar el stock de los vendedores.');
    }
  }

  Future<void> _abrir(String correo) async {
    final guardado = await abrirCargaVendedor(
      context,
      cargas: widget.cargas,
      pedidos: widget.pedidos,
      vendedorEmail: correo,
      vendedores: widget.vendedores,
      ahora: widget.ahora,
    );
    if (guardado == true) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final resumen = _resumen;
    if (_error != null && resumen == null) {
      return Text(
        _error!,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    if (resumen == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (resumen.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text('Ningún vendedor ha declarado su carga hoy.'),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final vendedor in resumen)
          _TarjetaVendedor(
            vendedor: vendedor,
            onTap: () => _abrir(vendedor.correo),
          ),
      ],
    );
  }
}

class _TarjetaVendedor extends StatelessWidget {
  const _TarjetaVendedor({required this.vendedor, required this.onTap});

  final _ResumenVendedor vendedor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  const Icon(Icons.local_shipping_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(vendedor.nombre, style: texto.titleMedium),
                  ),
                  Text(
                    'Le quedan ${vendedor.quedan}',
                    style: texto.titleSmall?.copyWith(
                      color: vendedor.quedan < 0
                          ? Theme.of(context).colorScheme.error
                          : null,
                    ),
                  ),
                ],
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 32,
                  dataRowMinHeight: 32,
                  dataRowMaxHeight: 36,
                  columnSpacing: 20,
                  columns: const [
                    DataColumn(label: Text('Producto')),
                    DataColumn(label: Text('Cargados'), numeric: true),
                    DataColumn(label: Text('Entregados'), numeric: true),
                    DataColumn(label: Text('Retornados'), numeric: true),
                    DataColumn(label: Text('Dañados'), numeric: true),
                    DataColumn(label: Text('Quedan'), numeric: true),
                  ],
                  rows: [
                    for (final fila in vendedor.filas)
                      DataRow(
                        cells: [
                          DataCell(Text(fila.nombre)),
                          DataCell(Text('${fila.cargados}')),
                          DataCell(Text('${fila.entregados}')),
                          DataCell(Text('${fila.retornados}')),
                          DataCell(Text('${fila.danados}')),
                          DataCell(
                            Text(fila.sinDetalle ? '—' : '${fila.quedan}'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
