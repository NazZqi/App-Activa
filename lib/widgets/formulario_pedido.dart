import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/cliente.dart';
import '../models/pedido.dart';

/// Abre el formulario de pedido nuevo. Sin [vendedores] el pedido queda para
/// [vendedorEmail]; con ellos (admin) se elige a quien enviarlo. Con
/// [inicial] edita ese pedido (y permite reasignarlo).
Future<Pedido?> pedirPedidoNuevo(
  BuildContext context, {
  String? vendedorEmail,
  List<Map<String, String>> vendedores = const [],
  List<Cliente> clientes = const [],
  Pedido? inicial,
}) {
  return showModalBottomSheet<Pedido>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _FormularioPedido(
      vendedorEmail: inicial?.vendedorEmail ?? vendedorEmail,
      vendedores: vendedores,
      clientes: clientes,
      inicial: inicial,
    ),
  );
}

class _FormularioPedido extends StatefulWidget {
  const _FormularioPedido({
    this.vendedorEmail,
    required this.vendedores,
    required this.clientes,
    this.inicial,
  });

  final Pedido? inicial;
  final String? vendedorEmail;
  final List<Map<String, String>> vendedores;
  final List<Cliente> clientes;

  @override
  State<_FormularioPedido> createState() => _FormularioPedidoState();
}

class _FormularioPedidoState extends State<_FormularioPedido> {
  final _formKey = GlobalKey<FormState>();
  final _cliente = TextEditingController();
  final _focoCliente = FocusNode();
  final _direccion = TextEditingController();
  final _zona = TextEditingController();
  final _telefono = TextEditingController();
  final _bidones = TextEditingController(text: '1');
  final _notas = TextEditingController();
  late String? _vendedor = _vendedorValido(widget.vendedorEmail);
  late bool _prioridad = widget.inicial?.prioridad ?? false;

  /// El desplegable falla con un valor que no esta en la lista.
  String? _vendedorValido(String? correo) {
    if (widget.vendedores.isEmpty) return correo;
    final buscado = correo?.toLowerCase().trim();
    for (final vendedor in widget.vendedores) {
      if (vendedor['correo']?.toLowerCase().trim() == buscado) {
        return vendedor['correo'];
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final inicial = widget.inicial;
    if (inicial != null) {
      _cliente.text = inicial.cliente;
      _direccion.text = inicial.direccion;
      _zona.text = inicial.zona;
      _telefono.text = inicial.telefono;
      _bidones.text = '${inicial.bidonesSolicitados}';
      _notas.text = inicial.notas;
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _cliente,
      _direccion,
      _zona,
      _telefono,
      _bidones,
      _notas,
    ]) {
      controller.dispose();
    }
    _focoCliente.dispose();
    super.dispose();
  }

  void _guardar() {
    if (!_formKey.currentState!.validate()) return;

    final inicial = widget.inicial;
    if (inicial != null) {
      Navigator.of(context).pop(
        inicial.copyWith(
          vendedorEmail: _vendedor,
          cliente: _cliente.text.trim(),
          direccion: _direccion.text.trim(),
          zona: _zona.text.trim(),
          telefono: _telefono.text.trim(),
          bidonesSolicitados: int.parse(_bidones.text),
          notas: _notas.text.trim(),
          prioridad: _prioridad,
        ),
      );
      return;
    }

    final ahora = DateTime.now();
    Navigator.of(context).pop(
      Pedido(
        id: 'ped_${ahora.microsecondsSinceEpoch}',
        vendedorEmail: _vendedor!,
        cliente: _cliente.text.trim(),
        direccion: _direccion.text.trim(),
        zona: _zona.text.trim(),
        telefono: _telefono.text.trim(),
        bidonesSolicitados: int.parse(_bidones.text),
        notas: _notas.text.trim(),
        prioridad: _prioridad,
        fechaCreacion: ahora,
      ),
    );
  }

  void _elegirCliente(Cliente cliente) {
    _direccion.text = cliente.direccion;
    _zona.text = cliente.zona;
    _telefono.text = cliente.telefono;
    _notas.text = cliente.notas;
  }

  Widget _campoCliente() {
    return RawAutocomplete<Cliente>(
      textEditingController: _cliente,
      focusNode: _focoCliente,
      displayStringForOption: (cliente) => cliente.nombre,
      optionsBuilder: (valor) =>
          widget.clientes.where((c) => c.coincide(valor.text)).take(20),
      onSelected: _elegirCliente,
      fieldViewBuilder: (context, controller, foco, enviar) => TextFormField(
        controller: controller,
        focusNode: foco,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Cliente',
          helperText: 'Escribe para buscar uno guardado',
        ),
        validator: _obligatorio,
        onFieldSubmitted: (_) => enviar(),
      ),
      optionsViewBuilder: (context, elegir, opciones) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 480),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final (i, cliente) in opciones.indexed)
                  Builder(
                    builder: (context) => ListTile(
                      // Marca la que se elige con Enter.
                      selected: AutocompleteHighlightedOption.of(context) == i,
                      title: Text(cliente.nombre),
                      subtitle: Text('${cliente.direccion}, ${cliente.zona}'),
                      onTap: () => elegir(cliente),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _obligatorio(String? valor) =>
      valor == null || valor.trim().isEmpty ? 'Obligatorio' : null;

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
                widget.inicial == null ? 'Nuevo pedido' : 'Editar pedido',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (widget.vendedores.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: _vendedor,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vendedor'),
                  items: [
                    for (final vendedor in widget.vendedores)
                      DropdownMenuItem(
                        value: vendedor['correo'],
                        child: Text(
                          vendedor['nombre'] ?? vendedor['correo']!,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (valor) => _vendedor = valor,
                  validator: _obligatorio,
                ),
              _campoCliente(),
              TextFormField(
                controller: _direccion,
                decoration: const InputDecoration(labelText: 'Dirección'),
                validator: _obligatorio,
              ),
              TextFormField(
                controller: _zona,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Comuna o sector'),
                validator: _obligatorio,
              ),
              TextFormField(
                controller: _telefono,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Teléfono de contacto',
                ),
                validator: _obligatorio,
              ),
              TextFormField(
                controller: _bidones,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Bidones pedidos'),
                validator: (valor) => (int.tryParse(valor ?? '') ?? 0) > 0
                    ? null
                    : 'Debe ser al menos 1',
              ),
              TextFormField(
                controller: _notas,
                decoration: const InputDecoration(
                  labelText: 'Notas (opcional)',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Prioridad'),
                subtitle: const Text('El cliente necesita el pedido antes'),
                value: _prioridad,
                onChanged: (valor) => setState(() => _prioridad = valor),
              ),
              FilledButton(
                onPressed: _guardar,
                child: Text(
                  widget.inicial == null ? 'Guardar pedido' : 'Guardar cambios',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
