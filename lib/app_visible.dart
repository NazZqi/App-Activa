import 'package:flutter/widgets.dart';

/// La pantalla se esta viendo. Con la pestaña oculta o el telefono bloqueado
/// no vale la pena consultar la base: se ahorran datos, bateria y cuota.
bool appVisible() {
  final estado = WidgetsBinding.instance.lifecycleState;
  return estado == null || estado == AppLifecycleState.resumed;
}
