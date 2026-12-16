import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/pedido.dart';

Future<CierrePedido?> pedirCierrePedido(BuildContext context, Pedido pedido) {
  return showModalBottomSheet<CierrePedido>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CompletarPedido(pedido: pedido),
  );
}

class _CompletarPedido extends StatefulWidget {
  const _CompletarPedido({required this.pedido});

  final Pedido pedido;

  @override
  State<_CompletarPedido> createState() => _CompletarPedidoState();
}

class _CompletarPedidoState extends State<_CompletarPedido> {
  final _formKey = GlobalKey<FormState>();
  late final _bidones = TextEditingController(
    text: '${widget.pedido.bidonesSolicitados}',
  );
  final _precio = TextEditingController();
  DocumentoVenta? _documento;
  FormaPago? _formaPago;
  bool _faltanOpciones = false;

  @override
  void dispose() {
    _bidones.dispose();
    _precio.dispose();
    super.dispose();
  }

  void _confirmar() {
    final camposValidos = _formKey.currentState!.validate();
    final opcionesElegidas = _documento != null && _formaPago != null;
    setState(() => _faltanOpciones = !opcionesElegidas);
    if (!camposValidos || !opcionesElegidas) return;

    Navigator.of(context).pop(
      CierrePedido(
        bidones: int.parse(_bidones.text),
        precio: int.parse(_precio.text),
        documento: _documento!,
        formaPago: _formaPago!,
      ),
    );
  }

  String? _mayorQueCero(String? valor) =>
      (int.tryParse(valor ?? '') ?? 0) > 0 ? null : 'Ingresa un número mayor a 0';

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
