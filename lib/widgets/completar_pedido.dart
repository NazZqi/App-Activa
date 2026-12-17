import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/pedido.dart';
import '../models/producto_inventario.dart';
import '../models/rut.dart';

/// Pide al vendedor los datos de la venta. Con [productos] (los que creo el
/// administrador) elige que entrego y cuantas unidades de cada uno; sin ellos
/// anota solo la cantidad de bidones. Con factura pide RUT, razon social y
/// giro, que parten con los [datosCliente] si ya se conocen.
Future<CierrePedido?> pedirCierrePedido(
  BuildContext context,
  Pedido pedido, {
  List<ProductoInventario> productos = const [],
  String? productoSugeridoId,
  DatosFactura? datosCliente,
}) {
  return showModalBottomSheet<CierrePedido>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CompletarPedido(
      pedido: pedido,
      productos: productos,
      productoSugeridoId: productoSugeridoId,
      datosCliente: datosCliente,
    ),
  );
}

class _Linea {
  _Linea({this.productoId, String cantidad = ''})
    : cantidad = TextEditingController(text: cantidad);

  String? productoId;
  final TextEditingController cantidad;
}

class _CompletarPedido extends StatefulWidget {
  const _CompletarPedido({
    required this.pedido,
    required this.productos,
    required this.productoSugeridoId,
    required this.datosCliente,
  });

  final Pedido pedido;
  final List<ProductoInventario> productos;
  final String? productoSugeridoId;
  final DatosFactura? datosCliente;

  @override
  State<_CompletarPedido> createState() => _CompletarPedidoState();
}

class _CompletarPedidoState extends State<_CompletarPedido> {
  final _formKey = GlobalKey<FormState>();
  late final _bidones = TextEditingController(
    text: '${widget.pedido.bidonesSolicitados}',
  );
  final _precio = TextEditingController();
  late final _rut = TextEditingController(text: widget.datosCliente?.rut);
  late final _razonSocial = TextEditingController(
    text: widget.datosCliente?.razonSocial,
  );
  late final _giro = TextEditingController(text: widget.datosCliente?.giro);
  late final List<_Linea> _lineas = [
    if (widget.productos.isNotEmpty)
      _Linea(
        productoId:
            widget.productos.any((p) => p.id == widget.productoSugeridoId)
            ? widget.productoSugeridoId
            : widget.productos.first.id,
        cantidad: '${widget.pedido.bidonesSolicitados}',
      ),
  ];

  /// Se liberan al cerrar: mientras se redibuja, el campo aun las usa.
  final List<_Linea> _retiradas = [];
  DocumentoVenta? _documento;
  FormaPago? _formaPago;
  bool _faltanOpciones = false;

  bool get _conProductos => widget.productos.isNotEmpty;

  @override
  void dispose() {
    for (final controller in [_bidones, _precio, _rut, _razonSocial, _giro]) {
      controller.dispose();
    }
    for (final linea in [..._lineas, ..._retiradas]) {
      linea.cantidad.dispose();
    }
    super.dispose();
  }

  void _confirmar() {
    final camposValidos = _formKey.currentState!.validate();
    final opcionesElegidas = _documento != null && _formaPago != null;
    setState(() => _faltanOpciones = !opcionesElegidas);
    if (!camposValidos || !opcionesElegidas) return;

    final productos = [
      for (final linea in _lineas)
        LineaProducto(
          id: linea.productoId!,
          nombre: widget.productos
              .firstWhere((producto) => producto.id == linea.productoId)
              .nombre,
          cantidad: int.parse(linea.cantidad.text),
        ),
    ];
    Navigator.of(context).pop(
      CierrePedido(
        bidones: _conProductos
            ? productos.fold(0, (total, linea) => total + linea.cantidad)
            : int.parse(_bidones.text),
        precio: int.parse(_precio.text),
        documento: _documento!,
        formaPago: _formaPago!,
        productos: productos,
        factura: _documento == DocumentoVenta.factura
            ? DatosFactura(
                rut: formatearRut(_rut.text),
                razonSocial: _razonSocial.text.trim(),
                giro: _giro.text.trim(),
              )
            : null,
      ),
    );
  }

  String? _mayorQueCero(String? valor) => (int.tryParse(valor ?? '') ?? 0) > 0
      ? null
      : 'Ingresa un número mayor a 0';

  String? _obligatorio(String? valor) =>
      valor == null || valor.trim().isEmpty ? 'Campo obligatorio' : null;

  String? _validarRut(String? valor) {
    if (_obligatorio(valor) != null) return 'Campo obligatorio';
    return esRutValido(valor!) ? null : 'RUT no válido';
  }

  Widget _opciones<T>(
    String titulo,
    List<T> valores,
    T? actual,
    String Function(T) etiqueta,
    ValueChanged<T> elegir,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(titulo, style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final valor in valores)
              ChoiceChip(
                label: Text(etiqueta(valor)),
                selected: valor == actual,
                onSelected: (_) => setState(() => elegir(valor)),
              ),
          ],
        ),
      ],
    );
  }

  Widget _lineaProducto(int indice) {
    final linea = _lineas[indice];
    return Row(
      key: ObjectKey(linea),
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<String>(
            initialValue: linea.productoId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Producto'),
            items: [
              for (final producto in widget.productos)
                DropdownMenuItem(
                  value: producto.id,
                  child: Text(producto.nombre, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (valor) => setState(() => linea.productoId = valor),
            validator: (valor) => valor == null ? 'Elige un producto' : null,
          ),
        ),
        Expanded(
          flex: 2,
          child: TextFormField(
            controller: linea.cantidad,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Cantidad'),
            validator: _mayorQueCero,
          ),
        ),
        if (_lineas.length > 1)
          IconButton(
            tooltip: 'Quitar producto',
            onPressed: () =>
                setState(() => _retiradas.add(_lineas.removeAt(indice))),
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                'Completar pedido de ${widget.pedido.cliente}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (_conProductos) ...[
                for (var i = 0; i < _lineas.length; i++) _lineaProducto(i),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _lineas.add(_Linea(productoId: null))),
                    icon: const Icon(Icons.add),
                    label: const Text('Agregar otro producto'),
                  ),
                ),
              ] else
                TextFormField(
                  controller: _bidones,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Bidones entregados',
                  ),
                  validator: _mayorQueCero,
                ),
              TextFormField(
                controller: _precio,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Precio total',
                  prefixText: '\$ ',
                ),
                validator: _mayorQueCero,
              ),
              _opciones(
                'Documento',
                DocumentoVenta.values,
                _documento,
                (item) => item.etiqueta,
                (item) => _documento = item,
              ),
              if (_documento == DocumentoVenta.factura) ...[
                TextFormField(
                  controller: _rut,
                  decoration: const InputDecoration(
                    labelText: 'RUT para la factura',
                  ),
                  validator: _validarRut,
                ),
                TextFormField(
                  controller: _razonSocial,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Razón social'),
                  validator: _obligatorio,
                ),
                TextFormField(
                  controller: _giro,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Giro'),
                  validator: _obligatorio,
                ),
              ],
              _opciones(
                'Forma de pago',
                FormaPago.values,
                _formaPago,
                (item) => item.etiqueta,
                (item) => _formaPago = item,
              ),
              if (_faltanOpciones)
                Text(
                  'Elige el documento y la forma de pago.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton.icon(
                onPressed: _confirmar,
                icon: const Icon(Icons.check),
                label: const Text('Marcar como completado'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
