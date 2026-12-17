import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'supabase_rest_service.dart';

class SupabaseAuthUser {
  const SupabaseAuthUser({required this.id, required this.email, this.name});

  final String id;
  final String email;
  final String? name;

  String? get displayName => name;
  String get uid => id;

  factory SupabaseAuthUser.fromJson(Map<String, dynamic> json) {
    final metadata = json['user_metadata'];
    final meta = metadata is Map ? Map<String, dynamic>.from(metadata) : {};
    return SupabaseAuthUser(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString().toLowerCase().trim() ?? '',
      name: (meta['name'] ?? meta['full_name'] ?? meta['display_name'])
          ?.toString()
          .trim(),
    );
  }

  SupabaseAuthUser copyWith({String? name}) {
    return SupabaseAuthUser(id: id, email: email, name: name ?? this.name);
  }
}

class SupabaseAuthSession {
  const SupabaseAuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.user,
    this.expira,
  });

  final String accessToken;
  final String refreshToken;
  final SupabaseAuthUser user;

  /// Cuando vence [accessToken]; nulo si Supabase no lo informa.
  final DateTime? expira;
}

class SupabaseAuthService {
  SupabaseAuthService({http.Client? client, DateTime Function()? ahora})
    : _client = client ?? http.Client(),
      _ahora = ahora ?? DateTime.now;

  /// Se renueva un poco antes para que ningun pedido salga con token vencido.
  static const _margen = Duration(minutes: 1);

  final http.Client _client;
  final DateTime Function() _ahora;
  final _sesionesExpiradas = StreamController<void>.broadcast();
  Future<void>? _renovacion;
  bool _cerrando = false;
  final _authChanges = StreamController<SupabaseAuthUser?>.broadcast();
  SupabaseAuthSession? _session;

  SupabaseAuthUser? get currentUser => _session?.user;
  String? get accessToken => _session?.accessToken;
  Stream<SupabaseAuthUser?> authStateChanges() async* {
    yield currentUser;
    yield* _authChanges.stream;
  }

  /// Avisa cuando Supabase ya no permite renovar y hay que volver a entrar.
  Stream<void> get sesionExpirada => _sesionesExpiradas.stream;

  /// Renueva el token si esta por vencer. Se llama antes de cada peticion.
  Future<void> asegurarSesion() {
    final expira = _session?.expira;
    if (expira == null || _ahora().isBefore(expira.subtract(_margen))) {
      return Future.value();
    }
    // Una sola renovacion a la vez: cada refresh_token sirve una vez.
    return _renovacion ??= _renovar().whenComplete(() => _renovacion = null);
  }

  Future<void> _renovar() async {
    final actual = _session!;
    try {
      final response = await _client
          .post(
            _authUri('token', {'grant_type': 'refresh_token'}),
            headers: _headers,
            body: jsonEncode({'refresh_token': actual.refreshToken}),
          )
          // Un socket colgado dejaria esperando a todas las peticiones.
          .timeout(const Duration(seconds: 10));
      // Se cerro sesion o entro otra cuenta mientras tanto.
      if (_session?.refreshToken != actual.refreshToken) return;

      if (const [400, 401, 403].contains(response.statusCode)) {
        _session = null;
        SupabaseConfig.accessToken = null;
        _authChanges.add(null);
        if (!_cerrando) _sesionesExpiradas.add(null);
        return;
      }

      _session = _sessionFromJson(_decode(response));
      SupabaseConfig.accessToken = _session!.accessToken;
    } catch (e) {
      // Sin red o error del servidor: se reintenta en la proxima peticion.
      debugPrint('No se pudo renovar la sesion: $e');
    }
  }

  Uri _authUri(String path, [Map<String, String>? query]) {
    final authUrl = SupabaseConfig.restUrl.replaceFirst(
      '/rest/v1/',
      '/auth/v1/',
    );
    final base = authUrl.endsWith('/') ? authUrl : '$authUrl/';
    return Uri.parse('$base$path').replace(queryParameters: query);
  }

  Map<String, String> get _headers {
    return {
      'apikey': SupabaseConfig.anonKey,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  Map<String, String> get _authHeaders {
    final token = _session?.accessToken;
    return {
      ..._headers,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<SupabaseAuthSession> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final response = await _client.post(
      _authUri('token', {'grant_type': 'password'}),
      headers: _headers,
      body: jsonEncode({'email': email, 'password': password}),
    );
    final decoded = _decode(response);
    _session = _sessionFromJson(decoded);
    SupabaseConfig.accessToken = _session?.accessToken;
    SupabaseConfig.renovarSesion = asegurarSesion;
    _authChanges.add(_session?.user);
    return _session!;
  }

  Future<SupabaseAuthUser> signUp({
    required String email,
    required String password,
    String? name,
    bool keepCurrentSession = false,
  }) async {
    final response = await _client.post(
      _authUri('signup'),
      headers: _headers,
      body: jsonEncode({
        'email': email,
        'password': password,
        'data': {if (name != null && name.trim().isNotEmpty) 'name': name},
      }),
    );
    final decoded = _decode(response);
    final userJson = decoded['user'] is Map ? decoded['user'] : decoded;
    final user = SupabaseAuthUser.fromJson(Map<String, dynamic>.from(userJson));

    final sessionJson = decoded['session'];
    if (!keepCurrentSession && sessionJson is Map) {
      _session = _sessionFromJson(Map<String, dynamic>.from(sessionJson));
      SupabaseConfig.accessToken = _session?.accessToken;
      SupabaseConfig.renovarSesion = asegurarSesion;
      _authChanges.add(_session?.user);
    }

    return user;
  }

  Future<SupabaseAuthUser> createConfirmedUser({
    required String email,
    required String password,
    String? name,
  }) async {
    await asegurarSesion();
    final token = _session?.accessToken;
    if (token == null || token.isEmpty) {
      throw const SupabaseAuthException(
        'Sesion de administrador requerida.',
        401,
      );
    }

    final endpoint = Uri.base.resolve('/api/create-user');
    final response = await _client.post(
      endpoint,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'email': email,
        'password': password,
        if (name != null && name.trim().isNotEmpty) 'name': name,
      }),
    );

    if (response.statusCode == 404 &&
        (Uri.base.host == 'localhost' || Uri.base.host == '127.0.0.1')) {
      return signUp(
        email: email,
        password: password,
        name: name,
        keepCurrentSession: true,
      );
    }

    final decoded = _decode(response);
    final userJson = decoded['user'] is Map ? decoded['user'] : decoded;
    return SupabaseAuthUser.fromJson(Map<String, dynamic>.from(userJson));
  }

  Future<SupabaseAuthUser> registerPublicUser({
    required String email,
    required String password,
    required String name,
    String telefono = '',
    String region = '',
    String comuna = '',
    String direccion = '',
  }) async {
    final endpoint = Uri.base.resolve('/api/register-user');
    final response = await _client.post(
      endpoint,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'email': email,
        'password': password,
        'name': name,
        'telefono': telefono,
        'region': region,
        'comuna': comuna,
        'direccion': direccion,
      }),
    );

    if (response.statusCode == 404 &&
        (Uri.base.host == 'localhost' || Uri.base.host == '127.0.0.1')) {
      return signUp(
        email: email,
        password: password,
        name: name,
        keepCurrentSession: true,
      );
    }

    final decoded = _decode(response);
    final userJson = decoded['user'] is Map ? decoded['user'] : decoded;
    return SupabaseAuthUser.fromJson(Map<String, dynamic>.from(userJson));
  }

  Future<void> updatePassword(String password) async {
    await asegurarSesion();
    final response = await _client.put(
      _authUri('user'),
      headers: _authHeaders,
      body: jsonEncode({'password': password}),
    );
    _decode(response);
  }

  Future<void> updateDisplayName(String name) async {
    await asegurarSesion();
    final response = await _client.put(
      _authUri('user'),
      headers: _authHeaders,
      body: jsonEncode({
        'data': {'name': name},
      }),
    );
    final decoded = _decode(response);
    final updated = SupabaseAuthUser.fromJson(decoded);
    final actual = _session;
    if (actual == null) return;
    _session = SupabaseAuthSession(
      accessToken: actual.accessToken,
      refreshToken: actual.refreshToken,
      user: updated,
      expira: actual.expira,
    );
    _authChanges.add(updated);
  }

  Future<void> sendPasswordResetEmail(String email) async {
    final response = await _client.post(
      _authUri('recover'),
      headers: _headers,
      body: jsonEncode({'email': email}),
    );
    _decode(response);
  }

  Future<void> signOut() async {
    // Con un token vencido Supabase no revoca el refresh_token.
    _cerrando = true;
    await asegurarSesion();
    _cerrando = false;
    if (_session != null) {
      await _client.post(_authUri('logout'), headers: _authHeaders);
    }
    _session = null;
    SupabaseConfig.accessToken = null;
    _authChanges.add(null);
  }

  Map<String, dynamic> _decode(http.Response response) {
    final body = response.body.trim();
    final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
    final data = decoded is Map<String, dynamic>
        ? decoded
        : Map<String, dynamic>.from(decoded as Map);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message =
          data['msg'] ??
          data['message'] ??
          data['error_description'] ??
          data['error'] ??
          response.reasonPhrase ??
          'Error de Supabase Auth';
      throw SupabaseAuthException(message.toString(), response.statusCode);
    }
    return data;
  }

  SupabaseAuthSession _sessionFromJson(Map<String, dynamic> json) {
    final userJson = json['user'];
    if (userJson is! Map) {
      throw const SupabaseAuthException('Supabase no devolvio usuario.', 500);
    }
    final segundos = json['expires_in'];
    return SupabaseAuthSession(
      expira: segundos is num
          ? _ahora().add(Duration(seconds: segundos.toInt()))
          : null,
      accessToken: json['access_token']?.toString() ?? '',
      refreshToken: json['refresh_token']?.toString() ?? '',
      user: SupabaseAuthUser.fromJson(Map<String, dynamic>.from(userJson)),
    );
  }
}

class SupabaseAuthException implements Exception {
  const SupabaseAuthException(this.message, this.statusCode);

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}

/// Las pruebas lo cambian por uno que no sale a la red.
SupabaseAuthService supabaseAuth = SupabaseAuthService();
