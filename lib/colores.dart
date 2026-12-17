import 'package:flutter/material.dart';

/// Paleta del logo de Activa. El verde queda solo para "entregado" y avisos
/// de exito.
const azulActiva = Color(0xFF0B66A8);
const azulActivaMedio = Color(0xFF1479C4);
const azulActivaOscuro = Color(0xFF0A3D66);
const azulActivaClaro = Color(0xFFD6ECFA);
const celesteActiva = Color(0xFF30A0F0);

/// Verde legible para textos e iconos de exito en tema claro y oscuro.
Color verdeExito(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Colors.green.shade300
    : Colors.green.shade800;
