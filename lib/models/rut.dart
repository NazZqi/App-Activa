/// Deja solo digitos y la K final, sin puntos ni guion.
String _limpiarRut(String texto) =>
    texto.replaceAll(RegExp(r'[^0-9kK]'), '').toUpperCase();

/// Digito verificador (modulo 11) del cuerpo numerico de un RUT.
String digitoVerificadorRut(String cuerpo) {
  var suma = 0;
  var multiplo = 2;
  for (var i = cuerpo.length - 1; i >= 0; i--) {
    suma += int.parse(cuerpo[i]) * multiplo;
    multiplo = multiplo == 7 ? 2 : multiplo + 1;
  }
  final resto = 11 - suma % 11;
  if (resto == 11) return '0';
  if (resto == 10) return 'K';
  return '$resto';
}

/// Un RUT chileno valido con su digito verificador, con o sin puntos.
bool esRutValido(String texto) {
  final limpio = _limpiarRut(texto);
  if (limpio.length < 2 || limpio.length > 9) return false;
  final cuerpo = limpio.substring(0, limpio.length - 1);
  if (!RegExp(r'^\d+$').hasMatch(cuerpo)) return false;
  return digitoVerificadorRut(cuerpo) == limpio[limpio.length - 1];
}

/// "761234567" -> "76.123.456-7". Si no parece un RUT lo devuelve igual.
String formatearRut(String texto) {
  final limpio = _limpiarRut(texto);
  if (limpio.length < 2) return texto.trim();
  final cuerpo = limpio.substring(0, limpio.length - 1);
  final grupos = <String>[];
  for (var fin = cuerpo.length; fin > 0; fin -= 3) {
    grupos.insert(0, cuerpo.substring(fin - 3 < 0 ? 0 : fin - 3, fin));
  }
  return '${grupos.join('.')}-${limpio[limpio.length - 1]}';
}
