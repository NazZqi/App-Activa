import 'package:flutter/material.dart';

import '../models/facturas.dart';
import '../models/pedido.dart';

/// Las ventas con factura, para emitirlas con los datos a la vista: neto,
/// IVA y total de cada una, marcar las ya emitidas y exportar a Excel.
class FacturasAdmin extends StatefulWidget {
  const FacturasAdmin({
    super.key,
    required this.facturas,
    required this.nombreVendedor,
    required this.onMarcar,
    required this.onExportar,
  });

  final List<Pedido> facturas;
  final String Function(String correo) nombreVendedor;
  final Future<void> Function(Pedido pedido, bool facturada) onMarcar;

  /// Recibe las facturas que se ven con el filtro actual.
  final void Function(List<Pedido> visibles) onExportar;

  @override
  State<FacturasAdmin> createState() => _FacturasAdminState();
}

class _FacturasAdminState extends State<FacturasAdmin> {
  bool _soloPorFacturar = true;

  @override
  Widget build(BuildContext context) {
    final visibles = [
      for (final pedido in widget.facturas)
        if (!_soloPorFacturar || !pedido.facturada) pedido,
    ];
    final totales = totalesFacturas(visibles);
    final porFacturar = widget.facturas.where((p) => !p.facturada).length;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text('Por facturar ($porFacturar)'),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Todas (${widget.facturas.length})'),
                    ),
                  ],
                  selected: {_soloPorFacturar},
                  onSelectionChanged: (valor) =>
                      setState(() => _soloPorFacturar = valor.first),
                ),
                OutlinedButton.icon(
                  onPressed: visibles.isEmpty
                      ? null
                      : () => widget.onExportar(visibles),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Exportar a Excel'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    Text('${visibles.length} facturas'),
                    Text('Neto ${formatearPesos(totales.neto)}'),
                    Text('IVA ${formatearPesos(totales.iva)}'),
                    Text(
                      'Total ${formatearPesos(totales.total)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
            if (visibles.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('No hay facturas por emitir.')),
              ),
            for (final pedido in visibles)
              _TarjetaFactura(
                pedido: pedido,
                vendedor: widget.nombreVendedor(pedido.vendedorEmail),
                onMarcar: widget.onMarcar,
              ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaFactura extends StatelessWidget {
  const _TarjetaFactura({
    required this.pedido,
    required this.vendedor,
    required this.onMarcar,
  });

  final Pedido pedido;
  final String vendedor;
  final Future<void> Function(Pedido pedido, bool facturada) onMarcar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final cierre = pedido.cierre!;
    final datos = cierre.factura;
    final partes = desglosarIva(cierre.precio);
    final sinDatos =
        datos == null ||
        datos.rut.isEmpty ||
        datos.razonSocial.isEmpty ||
        datos.giro.isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    datos == null || datos.razonSocial.isEmpty
                        ? pedido.cliente
                        : datos.razonSocial,
                    style: texto.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(pedido.facturada ? 'Facturada' : 'Por facturar'),
                  avatar: Icon(
                    pedido.facturada
                        ? Icons.check_circle
                        : Icons.pending_outlined,
                    size: 18,
                    color: pedido.facturada ? Colors.green : Colors.orange,
                  ),
                ),
              ],
            ),
            if (datos != null && datos.razonSocial.isNotEmpty)
              Text('Cliente: ${pedido.cliente}'),
            Text(
              sinDatos
                  ? 'Faltan datos de factura: pídelos al cliente.'
                  : 'RUT ${datos.rut} · Giro: ${datos.giro}',
              style: sinDatos
                  ? TextStyle(color: Theme.of(context).colorScheme.error)
                  : null,
            ),
            Text('${pedido.direccion}, ${pedido.zona}'),
            Text(
              '${fechaHora(pedido.fechaCompletado ?? pedido.fechaCreacion)} · '
              '$vendedor · ${resumenProductos(cierre)}',
              style: texto.bodySmall,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 16,
                    children: [
                      Text('Neto ${formatearPesos(partes.neto)}'),
                      Text('IVA ${formatearPesos(partes.iva)}'),
                      Text(
                        'Total ${formatearPesos(cierre.precio)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                pedido.facturada
                    ? TextButton(
                        onPressed: () => onMarcar(pedido, false),
                        child: const Text('Deshacer'),
                      )
                    : FilledButton(
                        onPressed: () => onMarcar(pedido, true),
                        child: const Text('Marcar facturada'),
                      ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "2 × 20L, 1 × Soda" o "3 bidones" en las ventas sin detalle.
String resumenProductos(CierrePedido cierre) => cierre.productos.isEmpty
    ? '${cierre.bidones} bidones'
    : cierre.productos
          .map((linea) => '${linea.cantidad} × ${linea.nombre}')
          .join(', ');
