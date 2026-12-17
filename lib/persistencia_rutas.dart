import 'dart:async';

import 'roles.dart';
import 'services/supabase_auth_service.dart';
import 'services/supabase_rest_service.dart';

String empresaUsuarioKey() {
  try {
    final user = supabaseAuth.currentUser;
    final identificador = user?.email.toLowerCase().trim() ?? user?.uid;

    if (identificador != null && identificador.trim().isNotEmpty) {
      return 'empresa_vinculada_usuario_$identificador';
    }
  } catch (_) {}
  return 'empresa_vinculada_usuario_local';
}

Future<String> empresaOperativaKey() async {
  final keys = await _empresaKeysCandidatas();
  return keys.isNotEmpty ? keys.first : empresaUsuarioKey();
}

Future<Set<String>> _empresaKeysCandidatas({bool estricto = false}) async {
  final fallback = empresaUsuarioKey();
  final keys = <String>{};
  final user = supabaseAuth.currentUser;
  final email = user?.email.toLowerCase().trim();
  final uid = user?.uid.trim();

  if (email != null && email.isNotEmpty) {
    final rows = await supabaseRest.select(
      'usuarios_empresas',
      filters: {'id': SupabaseConfig.eq(email)},
      limit: 1,
      estricto: estricto,
    );
    final empresaKey = rows.isNotEmpty
        ? (rows.first['empresa_key'] ?? rows.first['empresaKey'])
              ?.toString()
              .trim()
        : null;
    if (empresaKey != null && empresaKey.isNotEmpty) {
      keys.add(empresaKey);
    }
  }

  for (final identificador in [email, uid].whereType<String>()) {
    if (identificador.trim().isNotEmpty) {
      keys.add(identificador.trim());
    }
  }

  keys.add(fallback);
  return keys.where((key) => key.trim().isNotEmpty).toSet();
}

Future<void> vincularUsuarioAEmpresaActual(String email) async {
  final emailNormalizado = email.toLowerCase().trim();
  if (emailNormalizado.isEmpty) {
    return;
  }

  final empresaKey = await empresaOperativaKey();
  await supabaseRest.upsert('usuarios_empresas', {
    'id': emailNormalizado,
    'empresa_key': empresaKey,
    'empresaKey': empresaKey,
    'actualizado': DateTime.now().toIso8601String(),
  }, onConflict: 'id');
}

Future<List<Map<String, dynamic>>> cargarNotificacionesInternas() async {
  final key = await empresaOperativaKey();
  final rows = await supabaseRest.select(
    'notificaciones_internas',
    filters: {'id': SupabaseConfig.eq(key)},
    limit: 1,
  );

  return _mapearListaDinamica(rows.isNotEmpty ? rows.first['lista'] : null);
}

Stream<List<Map<String, dynamic>>> escucharNotificacionesInternas() {
  return Stream.fromFuture(cargarNotificacionesInternas());
}

Future<void> guardarNotificacionesInternas(
  List<Map<String, dynamic>> notificaciones,
) async {
  final key = await empresaOperativaKey();
  await supabaseRest.upsert('notificaciones_internas', {
    'id': key,
    'lista': notificaciones,
    'actualizado': DateTime.now().toIso8601String(),
  }, onConflict: 'id');
}

String conductoresUsuarioKey() {
  return empresaUsuarioKey();
}

/// Con [estricto] un error de Supabase se propaga en vez de verse como una
/// lista vacia.
Future<List<Map<String, String>>> cargarConductoresVinculados({
  bool estricto = false,
}) async {
  final keys = await _empresaKeysCandidatas(estricto: estricto);
  for (final key in keys) {
    final rows = await supabaseRest.select(
      'conductores_empresas',
      filters: {'id': SupabaseConfig.eq(key)},
      limit: 1,
      estricto: estricto,
    );
    final conductores = rows.isNotEmpty
        ? _mapearConductores(rows.first['lista'])
        : const <Map<String, String>>[];
    if (conductores.isNotEmpty) {
      return conductores;
    }
  }

  return _cargarRepartidoresDesdeSupabase(estricto: estricto);
}

Future<List<Map<String, String>>> _cargarRepartidoresDesdeSupabase({
  bool estricto = false,
}) async {
  final repartidores = <Map<String, String>>[];
  final vistos = <String>{};
  final roles = await supabaseRest.select(
    'roles_usuarios',
    filters: {
      'rol': SupabaseConfig.eq(RolUsuario.repartidor.valor),
      'deshabilitado': SupabaseConfig.eq('false'),
    },
    estricto: estricto,
  );

  for (final rol in roles) {
    final correo = rol['id']?.toString().toLowerCase().trim() ?? '';
    if (correo.isEmpty ||
        vistos.contains(correo) ||
        rol['deshabilitado'] == true) {
      continue;
    }

    final perfiles = await supabaseRest.select(
      'perfiles_usuarios',
      filters: {'id': SupabaseConfig.eq(correo)},
      limit: 1,
    );
    final perfil = perfiles.isNotEmpty ? perfiles.first : rol;
    final nombre = (perfil['nombre'] ?? correo).toString().trim();

    vistos.add(correo);
    repartidores.add({
      'nombre': nombre.isNotEmpty ? nombre : 'Repartidor',
      'rut': perfil['rut']?.toString().trim() ?? '',
      'correo': correo,
      'telefono': perfil['telefono']?.toString().trim() ?? '',
      'rol': RolUsuario.repartidor.valor,
    });
  }

  return repartidores;
}

List<Map<String, String>> _mapearConductores(dynamic lista) {
  if (lista is! List) {
    return [];
  }

  return lista
      .whereType<Map>()
      .map(
        (conductor) => conductor.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        ),
      )
      .where((element) => element.isNotEmpty)
      .toList();
}

List<Map<String, dynamic>> _mapearListaDinamica(dynamic lista) {
  if (lista is! List) {
    return [];
  }

  return lista
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}

Future<List<Map<String, String>>> cargarRepartidoresAsignables({
  bool estricto = false,
}) async {
  final conductores = await cargarConductoresVinculados(estricto: estricto);
  return conductores.where(esConductorRepartidor).toList();
}

bool esConductorRepartidor(Map<String, String> conductor) {
  return conductor['rol']?.toString().trim() == 'repartidor';
}

Future<void> guardarConductoresVinculados(
  List<Map<String, String>> conductores,
) async {
  final key = await empresaOperativaKey();
  await supabaseRest.upsert('conductores_empresas', {
    'id': key,
    'lista': conductores,
    'actualizado': DateTime.now().toIso8601String(),
  }, onConflict: 'id');
}

Future<void> eliminarRepartidorDeSistema(String email) async {
  final emailNormalizado = email.toLowerCase().trim();
  if (emailNormalizado.isEmpty) {
    return;
  }

  final conductores = await cargarConductoresVinculados();
  conductores.removeWhere((conductor) {
    final correo = conductor['correo']?.toLowerCase().trim();
    return correo == emailNormalizado;
  });
  await guardarConductoresVinculados(conductores);

  await supabaseRest.delete(
    'perfiles_usuarios',
    filters: {'id': SupabaseConfig.eq(emailNormalizado)},
  );
  await supabaseRest.delete(
    'roles_usuarios',
    filters: {'id': SupabaseConfig.eq(emailNormalizado)},
  );
}

Future<Map<String, String>?> buscarConductorPorEmail(String email) async {
  final emailNormalizado = email.toLowerCase().trim();
  if (emailNormalizado.isEmpty) {
    return null;
  }

  final conductores = await cargarConductoresVinculados();
  for (final conductor in conductores) {
    final correo = conductor['correo']?.toLowerCase().trim();
    if (correo == emailNormalizado) {
      return conductor;
    }
  }

  return null;
}

Future<void> actualizarDatosRepartidorEnSistema({
  required String email,
  required String nombre,
  required String telefono,
}) async {
  final emailNormalizado = email.toLowerCase().trim();
  if (emailNormalizado.isEmpty) {
    return;
  }

  final conductores = await cargarConductoresVinculados();
  var conductoresActualizados = false;
  final nuevosConductores = conductores.map((conductor) {
    final mutable = Map<String, String>.from(conductor);
    final correo = mutable['correo']?.toLowerCase().trim();
    if (correo == emailNormalizado) {
      mutable['nombre'] = nombre;
      mutable['telefono'] = telefono;
      conductoresActualizados = true;
    }
    return mutable;
  }).toList();
  if (conductoresActualizados) {
    await guardarConductoresVinculados(nuevosConductores);
  }

  await supabaseRest.upsert('perfiles_usuarios', {
    'id': emailNormalizado,
    'email': emailNormalizado,
    if (nombre.trim().isNotEmpty) 'nombre': nombre.trim(),
    'telefono': telefono.trim(),
    'actualizado': DateTime.now().toIso8601String(),
  }, onConflict: 'id');
}
