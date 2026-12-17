import 'package:flutter/material.dart';

import '../models/cliente.dart';

/// Pide los datos de un cliente nuevo o, con [actual], corrige los de uno
/// existente. El nombre y la direccion forman su identidad: al editar no se
/// pueden cambiar.
Future<Cliente?> pedirCliente(BuildContext context, {Cliente? actual}) {
  return showDialog<Cliente>(
    context: context,
    builder: (_) => _FormularioCliente(actual: actual),
  );
}

class _FormularioCliente extends StatefulWidget {
  const _FormularioCliente({this.actual});

  final Cliente? actual;

  @override
  State<_FormularioCliente> createState() => _FormularioClienteState();
}

class _FormularioClienteState extends State<_FormularioCliente> {
  final _formKey = GlobalKey<FormState>();
  late final _nombre = TextEditingController(text: widget.actual?.nombre);
  late final _direccion = TextEditingController(text: widget.actual?.direccion);
  late final _zona = TextEditingController(text: widget.actual?.zona);
  late final _telefono = TextEditingController(text: widget.actual?.telefono);
  late final _notas = TextEditingController(text: widget.actual?.notas);

  @override
  void dispose() {
    for (final controller in [_nombre, _direccion, _zona, _telefono, _notas]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _obligatorio(String? valor) =>
      valor == null || valor.trim().isEmpty ? 'Obligatorio' : null;

  void _guardar() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      Cliente(
        nombre: _nombre.text.trim(),
        direccion: _direccion.text.trim(),
        zona: _zona.text.trim(),
        telefono: _telefono.text.trim(),
        notas: _notas.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editando = widget.actual != null;
    return AlertDialog(
      title: Text(editando ? 'Editar cliente' : 'Nuevo cliente'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                TextFormField(
                  controller: _nombre,
                  enabled: !editando,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                  validator: _obligatorio,
                ),
                TextFormField(
                  controller: _direccion,
                  enabled: !editando,
                  decoration: const InputDecoration(labelText: 'Dirección'),
                  validator: _obligatorio,
                ),
                if (editando)
                  Text(
                    'Para cambiar el nombre o la dirección, crea el cliente '
                    'de nuevo.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                TextFormField(
                  controller: _zona,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Comuna o sector',
                  ),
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
                  controller: _notas,
                  decoration: const InputDecoration(
                    labelText: 'Notas (opcional)',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardar,
          child: Text(editando ? 'Guardar cambios' : 'Guardar cliente'),
        ),
      ],
    );
  }
}
