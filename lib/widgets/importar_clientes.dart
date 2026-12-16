import 'package:flutter/material.dart';

import '../models/cliente.dart';

/// Pide la lista de clientes pegada y devuelve los que se pudieron leer.
Future<List<Cliente>?> pedirClientesAImportar(BuildContext context) {
  return showDialog<List<Cliente>>(
    context: context,
    builder: (_) => const _ImportarClientes(),
  );
}

class _ImportarClientes extends StatefulWidget {
  const _ImportarClientes();

  @override
  State<_ImportarClientes> createState() => _ImportarClientesState();
}

class _ImportarClientesState extends State<_ImportarClientes> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lectura = leerClientes(_texto.text);
    return AlertDialog(
      title: const Text('Cargar clientes'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              const Text(
                'Copia las filas desde Excel y pégalas aquí, con las columnas: '
                'nombre, dirección, comuna, teléfono y notas (opcional).',
              ),
              TextField(
                controller: _texto,
                minLines: 6,
                maxLines: 10,
                decoration: const InputDecoration(labelText: 'Lista'),
                onChanged: (_) => setState(() {}),
              ),
              Text('${lectura.clientes.length} clientes listos para cargar'),
              if (lectura.lineasMalas.isNotEmpty)
                Text(
                  'Faltan datos en las líneas: '
                  '${lectura.lineasMalas.take(10).join(', ')}'
                  '${lectura.lineasMalas.length > 10 ? '…' : ''}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: lectura.clientes.isEmpty
              ? null
              : () => Navigator.pop(context, lectura.clientes),
          child: const Text('Cargar'),
        ),
      ],
    );
  }
}
