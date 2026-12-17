part of 'main.dart';

class PantallaConductores extends StatefulWidget {
  const PantallaConductores({super.key});

  @override
  State<PantallaConductores> createState() => _PantallaConductoresState();
}

class _PantallaConductoresState extends State<PantallaConductores> {
  final _formKey = GlobalKey<FormState>();
  final _nombreController = TextEditingController();
  final _rutController = TextEditingController();
  final _correoController = TextEditingController();
  final _telefonoController = TextEditingController();
  Timer? _mensajeExitoTimer;

  Map<String, String>? _empresa;
  List<Map<String, String>> _conductores = [];
  Set<String> _pendientesCambioClave = {};
  bool _cargando = true;
  String? _mensajeError;
  String? _mensajeExito;

  @override
  void initState() {
    super.initState();
    _telefonoController.text = TelefonoFormatter.paisPorDefecto.prefijo;
    _cargarDatos();
  }

  @override
  void dispose() {
    _mensajeExitoTimer?.cancel();
    _nombreController.dispose();
    _rutController.dispose();
    _correoController.dispose();
    _telefonoController.dispose();
    super.dispose();
  }

  void _mostrarMensajeExitoTemporal(String mensaje) {
    _mensajeExitoTimer?.cancel();
    setState(() {
      _mensajeError = null;
      _mensajeExito = mensaje;
    });

    _mensajeExitoTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) {
        return;
      }

      setState(() {
        if (_mensajeExito == mensaje) {
          _mensajeExito = null;
        }
      });
    });
  }

  String? _validarRequerido(String? valor) {
    if (valor == null || valor.trim().isEmpty) {
      return 'Campo obligatorio';
    }

    return null;
  }

  String? _validarRut(String? valor) {
    final requerido = _validarRequerido(valor);
    if (requerido != null) {
      return requerido;
    }

    final rutValido = RegExp(
      r'^\d{1,2}\.\d{3}\.\d{3}-[\dK]$',
    ).hasMatch(valor!.trim().toUpperCase());

    if (!rutValido) {
      return 'El RUT debe tener formato XX.XXX.XXX-X o X.XXX.XXX-X';
    }

    return null;
  }

  String? _validarCorreo(String? valor) {
    final requerido = _validarRequerido(valor);
    if (requerido != null) {
      return requerido;
    }

    final correo = valor!.trim();
    final partes = correo.split('@');

    if (partes.length != 2 ||
        partes.any((parte) => parte.isEmpty) ||
        correo.contains(' ')) {
      return 'Ingresa un correo con un solo dominio valido';
    }

    final dominioValido = RegExp(
      r'^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$',
    ).hasMatch(partes.last);

    if (!dominioValido) {
      return 'Ingresa un correo con un solo dominio valido';
    }

    return null;
  }

  String _normalizarCorreo(String correo) {
    return correo.toLowerCase().trim();
  }

  String _mensajeErrorAmigable(Object error) {
    final texto = error.toString();
    if (texto.contains('Supabase') ||
        texto.contains('Unable to establish connection on channel')) {
      return 'No se pudo conectar con Supabase. Revisa la conexion, tablas y permisos de la base de datos.';
    }

    if (error is AppAuthException && error.message != null) {
      return error.message!;
    }

    return texto;
  }

  String _normalizarRutParaComparar(String rut) {
    return rut.replaceAll(RegExp(r'[^0-9kK]'), '').toUpperCase();
  }

  bool _rutYaRegistrado(String rut, {int? ignorarIndex}) {
    final rutNormalizado = _normalizarRutParaComparar(rut);
    if (rutNormalizado.isEmpty) {
      return false;
    }

    for (var i = 0; i < _conductores.length; i++) {
      if (i == ignorarIndex) {
        continue;
      }

      final rutConductor = _normalizarRutParaComparar(
        _conductores[i]['rut'] ?? '',
      );
      if (rutConductor == rutNormalizado) {
        return true;
      }
    }

    return false;
  }

  Future<void> _crearCuentaRepartidor({
    required String nombre,
    required String correo,
    required String contrasena,
  }) async {
    await supabaseAuth.createConfirmedUser(
      email: correo,
      password: contrasena,
      name: nombre,
    );
  }

  /// Correos que aun no cambian la clave temporal.
  Future<Set<String>> _cargarPendientesCambioClave(
    List<Map<String, String>> conductores,
  ) async {
    final correos = [
      for (final conductor in conductores)
        if (_normalizarCorreo(conductor['correo'] ?? '').isNotEmpty)
          '"${_normalizarCorreo(conductor['correo'] ?? '')}"',
    ];
    if (correos.isEmpty) return {};
    try {
      final rows = await supabaseRest.select(
        'roles_usuarios',
        select: 'id,debeCambiarContrasena',
        filters: {'id': 'in.(${correos.join(',')})'},
      );
      return {
        for (final row in rows)
          if (row['debeCambiarContrasena'] == true) row['id'].toString(),
      };
    } catch (_) {
      return {};
    }
  }

  /// La clave temporal se muestra una sola vez: no queda guardada en ningun
  /// lado.
  Future<void> _mostrarClaveTemporal(String correo, String clave) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clave temporal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Entregale esta clave a $correo. No se volvera a mostrar.'),
            const SizedBox(height: 12),
            SelectableText(
              clave,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: clave)),
            child: const Text('Copiar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Listo'),
          ),
        ],
      ),
    );
  }

  Future<void> _cargarDatos() async {
    final empresa = await _cargarEmpresaVinculada();
    final conductores = [
      // Las listas antiguas guardaban la clave temporal: se descarta.
      for (final conductor in await cargarConductoresVinculados())
        {...conductor}..remove('contrasenaTemporal'),
    ];
    final pendientes = await _cargarPendientesCambioClave(conductores);

    if (!mounted) {
      return;
    }

    setState(() {
      _empresa = empresa;
      _conductores = conductores;
      _pendientesCambioClave = pendientes;
      _cargando = false;
    });
  }

  Future<void> _registrarConductor() async {
    if (!_formKey.currentState!.validate()) {
      setState(() {
        _mensajeError = 'Debe completar todos los campos obligatorios.';
        _mensajeExito = null;
      });
      return;
    }

    final nombre = _nombreController.text.trim();
    final rut = _rutController.text.trim();
    final correo = _normalizarCorreo(_correoController.text);
    final telefono = TelefonoFormatter.normalizar(_telefonoController.text);
    final contrasenaTemporal = generarContrasenaTemporal();

    if (_rutYaRegistrado(rut)) {
      setState(() {
        _mensajeError = 'Ya existe un repartidor registrado con ese RUT.';
        _mensajeExito = null;
      });
      return;
    }

    final conductor = {
      'nombre': nombre,
      'rut': rut,
      'correo': correo,
      'telefono': telefono,
      'empresa': _empresa?['rut'] ?? _empresaUsuarioKey(),
      'rol': RolUsuario.repartidor.valor,
    };

    final confirmarAsociacion = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Asociar persona'),
          content: const Text('¿Quieres agregar a esta persona a tu empresa?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Confirmar'),
            ),
          ],
        );
      },
    );

    if (confirmarAsociacion != true) {
      return;
    }

    final conductoresActualizados = [..._conductores, conductor];

    try {
      await _crearCuentaRepartidor(
        nombre: nombre,
        correo: correo,
        contrasena: contrasenaTemporal,
      );
      try {
        await guardarCambioContrasenaRequerido(email: correo);
      } catch (error) {
        debugPrint(
          'No se pudo sincronizar cambio de contrasena requerido: $error',
        );
      }
      await guardarConductoresVinculados(conductoresActualizados);
      try {
        await actualizarTelefonoPerfilPorAdmin(
          email: correo,
          nombre: nombre,
          telefono: telefono,
        );
      } catch (error) {
        debugPrint('No se pudo sincronizar el perfil del repartidor: $error');
      }
    } on AppAuthException catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        _mensajeError = _mensajeErrorAmigable(e);
        _mensajeExito = null;
      });
      return;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _conductores = conductoresActualizados;
      _pendientesCambioClave.add(correo);
      _nombreController.clear();
      _rutController.clear();
      _correoController.clear();
      _telefonoController.text = TelefonoFormatter.paisPorDefecto.prefijo;
    });
    _mostrarMensajeExitoTemporal('Persona asociada correctamente a la empresa');
    await _mostrarClaveTemporal(correo, contrasenaTemporal);
  }

  Future<void> _editarRepartidor(int index) async {
    final repartidor = _conductores[index];
    final nombreController = TextEditingController(
      text: repartidor['nombre'] ?? '',
    );
    final rutController = TextEditingController(text: repartidor['rut'] ?? '');
    final correoController = TextEditingController(
      text: repartidor['correo'] ?? '',
    );
    final telefonoController = TextEditingController(
      text: TelefonoFormatter.formatearParaMostrar(
        repartidor['telefono'] ?? '',
      ),
    );
    final formKey = GlobalKey<FormState>();
    var rolSeleccionado = RolUsuario.desdeValor(repartidor['rol']);
    String? validarRutEdicion(String? valor) {
      final rutInvalido = _validarRut(valor);
      if (rutInvalido != null) {
        return rutInvalido;
      }

      if (_rutYaRegistrado(valor ?? '', ignorarIndex: index)) {
        return 'Ya existe un repartidor registrado con ese RUT.';
      }

      return null;
    }

    final repartidorActualizado = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Editar repartidor'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nombreController,
                        decoration: const InputDecoration(
                          labelText: 'Nombre completo',
                        ),
                        validator: _validarRequerido,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: rutController,
                        decoration: const InputDecoration(labelText: 'RUT'),
                        inputFormatters: [_RutInputFormatter()],
                        validator: validarRutEdicion,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: correoController,
                        decoration: const InputDecoration(
                          labelText: 'Correo electronico',
                        ),
                        keyboardType: TextInputType.emailAddress,
                        validator: _validarCorreo,
                      ),
                      const SizedBox(height: 12),
                      TelefonoFormField(
                        controller: telefonoController,
                        labelText: 'Telefono',
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<RolUsuario>(
                        initialValue: rolSeleccionado,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Rol'),
                        items: RolUsuario.values.map((rol) {
                          return DropdownMenuItem<RolUsuario>(
                            value: rol,
                            child: Text(rol.etiqueta),
                          );
                        }).toList(),
                        onChanged: (rol) {
                          if (rol == null) {
                            return;
                          }

                          setDialogState(() => rolSeleccionado = rol);
                        },
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            setDialogState(() {
                              rolSeleccionado =
                                  rolSeleccionado == RolUsuario.admin
                                  ? RolUsuario.repartidor
                                  : RolUsuario.admin;
                            });
                          },
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Cambiar rol'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    if (!formKey.currentState!.validate()) {
                      return;
                    }

                    Navigator.of(dialogContext).pop({
                      'nombre': nombreController.text.trim(),
                      'rut': rutController.text.trim(),
                      'correo': correoController.text.trim(),
                      'telefono': TelefonoFormatter.normalizar(
                        telefonoController.text,
                      ),
                      'empresa': repartidor['empresa'] ?? _empresaUsuarioKey(),
                      'rol': rolSeleccionado.valor,
                    });
                  },
                  child: const Text('Guardar cambios'),
                ),
              ],
            );
          },
        );
      },
    );

    if (repartidorActualizado == null) {
      return;
    }

    final repartidoresActualizados = [..._conductores];
    repartidoresActualizados[index] = repartidorActualizado;
    await guardarConductoresVinculados(repartidoresActualizados);
    await guardarRolUsuarioPorEmail(
      repartidorActualizado['correo'] ?? '',
      RolUsuario.desdeValor(repartidorActualizado['rol']),
    );
    if (RolUsuario.desdeValor(repartidorActualizado['rol']) ==
        RolUsuario.admin) {
      await vincularUsuarioAEmpresaActual(
        repartidorActualizado['correo'] ?? '',
      );
    }
    await actualizarTelefonoPerfilPorAdmin(
      email: repartidorActualizado['correo'] ?? '',
      nombre: repartidorActualizado['nombre'] ?? '',
      telefono: repartidorActualizado['telefono'] ?? '',
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _conductores = repartidoresActualizados;
    });
    _mostrarMensajeExitoTemporal('Repartidor actualizado correctamente.');
  }

  Future<void> _eliminarRepartidor(int index) async {
    final repartidor = _conductores[index];
    final nombre = repartidor['nombre']?.trim() ?? 'este repartidor';
    final correo = _normalizarCorreo(repartidor['correo'] ?? '');

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar repartidor'),
          content: Text(
            'Se eliminaran los datos, rutas y asignaciones de $nombre. '
            'Esta accion no se puede deshacer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Eliminar'),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
            ),
          ],
        );
      },
    );

    if (confirmar != true) {
      return;
    }

    final repartidoresActualizados = [..._conductores]..removeAt(index);

    try {
      await guardarConductoresVinculados(repartidoresActualizados);
      await eliminarRepartidorDeSistema(correo);
      await deshabilitarUsuarioRepartidor(correo);
    } on AppAuthException catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        _mensajeError = 'Error al eliminar repartidor: ${e.message}';
        _mensajeExito = null;
      });
      return;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _conductores = repartidoresActualizados;
      _pendientesCambioClave.remove(correo);
    });
    _mostrarMensajeExitoTemporal('Repartidor eliminado correctamente.');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Repartidores'),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
        actions: _accionesAdmin(context),
      ),
      drawer: _buildMenuDrawer(context, currentRoute: '/repartidores'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: _cargando
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          Icons.people_alt_outlined,
                          size: 72,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'Registro de repartidores',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Empresa: ${_empresa?['nombre'] ?? 'Usuario autenticado'}',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        _buildFormulario(),
                        const SizedBox(height: 24),
                        _buildListaConductores(),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFormulario() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _nombreController,
            decoration: const InputDecoration(
              labelText: 'Nombre completo',
              prefixIcon: Icon(Icons.person_outline),
            ),
            textInputAction: TextInputAction.next,
            validator: _validarRequerido,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _rutController,
            decoration: const InputDecoration(
              labelText: 'RUT',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            inputFormatters: [_RutInputFormatter()],
            textInputAction: TextInputAction.next,
            validator: _validarRut,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _correoController,
            decoration: const InputDecoration(
              labelText: 'Correo electronico',
              prefixIcon: Icon(Icons.email_outlined),
            ),
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            validator: _validarCorreo,
          ),
          const SizedBox(height: 16),
          TelefonoFormField(
            controller: _telefonoController,
            labelText: 'Telefono',
          ),
          const SizedBox(height: 20),
          if (_mensajeError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _mensajeError!,
                style: const TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          if (_mensajeExito != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _mensajeExito!,
                style: TextStyle(
                  color: verdeExito(context),
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          FilledButton.icon(
            onPressed: _registrarConductor,
            icon: const Icon(Icons.save_outlined),
            label: const Text(
              'Registrar repartidor',
              style: TextStyle(fontSize: 16),
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: azulActivaMedio,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListaConductores() {
    final colors = Theme.of(context).colorScheme;

    if (_conductores.isEmpty) {
      return Text(
        'No hay repartidores registrados.',
        textAlign: TextAlign.center,
        style: TextStyle(color: colors.onSurfaceVariant),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Repartidores registrados',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        ..._conductores.asMap().entries.map((entry) {
          final index = entry.key;
          final conductor = entry.value;
          final correo = _normalizarCorreo(conductor['correo'] ?? '');
          final clavePendiente = _pendientesCambioClave.contains(correo);
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Icon(
                      Icons.person_outline,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          conductor['nombre'] ?? '',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${conductor['rut'] ?? ''}\n'
                          '${conductor['correo'] ?? ''}\n'
                          '${conductor['telefono'] ?? ''}\n'
                          'Rol: ${conductor['rol'] ?? RolUsuario.repartidor.valor}'
                          '${clavePendiente ? '\nAun no cambia la clave temporal' : ''}',
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Editar repartidor',
                    onPressed: () => _editarRepartidor(index),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Eliminar repartidor',
                    onPressed: () => _eliminarRepartidor(index),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
