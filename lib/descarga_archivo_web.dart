import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Descarga [contenido] como CSV. Lleva la marca de orden de bytes UTF-8 para
/// que Excel lea bien las tildes y la ñ.
Future<bool> descargarArchivo(String nombre, String contenido) async {
  final bytes = Uint8List.fromList([
    0xEF,
    0xBB,
    0xBF,
    ...utf8.encode(contenido),
  ]);
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
  );
  final enlace = web.URL.createObjectURL(blob);
  final ancla = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = enlace
    ..download = nombre;
  web.document.body?.append(ancla);
  ancla.click();
  ancla.remove();
  web.URL.revokeObjectURL(enlace);
  return true;
}
