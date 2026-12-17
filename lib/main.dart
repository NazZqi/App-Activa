import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'menu_drawer.dart';
import 'persistencia_rutas.dart';
import 'pantalla_ruta.dart';
import 'roles.dart';
import 'pantalla_inventario.dart';
import 'pantalla_clientes.dart';
import 'pantalla_pedidos_admin.dart';
import 'pantalla_reportes.dart';
import 'pantalla_vendedor.dart';
import 'services/cola_offline.dart';
import 'services/pedidos_service.dart';
import 'perfil_usuario.dart';
import 'services/app_settings_service.dart';
import 'services/inventario_service.dart';
import 'services/supabase_auth_service.dart';
import 'services/supabase_auth_compat.dart';
import 'services/supabase_rest_service.dart';
import 'widgets/campana_notificaciones_admin.dart';
import 'widgets/menu_perfil_appbar.dart';
import 'widgets/telefono_form_field.dart';
import 'web_focus_helper.dart'
    if (dart.library.html) 'web_focus_helper_web.dart';
import 'cierre_sesion.dart';
import 'colores.dart';

part 'pantalla_acceso.dart';
part 'pantalla_conductores.dart';
part 'pantalla_inicio.dart';

String _empresaUsuarioKey() => empresaUsuarioKey();

class _EstadoSesion {
  const _EstadoSesion({
    required this.rol,
    required this.debeCambiarContrasena,
    required this.cuentaDeshabilitada,
  }) : error = false;

  /// No se pudo leer el rol: no se adivina, se ofrece reintentar.
  const _EstadoSesion.conError()
    : rol = RolUsuario.repartidor,
      debeCambiarContrasena = false,
      cuentaDeshabilitada = false,
      error = true;

  final RolUsuario rol;
  final bool debeCambiarContrasena;
  final bool cuentaDeshabilitada;
  final bool error;
}

Future<_EstadoSesion> _cargarEstadoSesion(User user) async {
  try {
    final resultadosIniciales = await Future.wait<Object>([
      usuarioDeshabilitado(user: user),
      cargarRolUsuario(user: user),
    ]).timeout(const Duration(seconds: 8));
    final deshabilitado = resultadosIniciales[0] as bool;
    final rol = resultadosIniciales[1] as RolUsuario;
    final requiereCambio = rol == RolUsuario.repartidor
        ? await debeCambiarContrasena(
            user: user,
          ).timeout(const Duration(seconds: 6), onTimeout: () => false)
        : false;

    return _EstadoSesion(
      rol: rol,
      debeCambiarContrasena: requiereCambio,
      cuentaDeshabilitada: deshabilitado,
    );
  } catch (error) {
    debugPrint('Error preparando estado de sesion: $error');
    return const _EstadoSesion.conError();
  }
}

Future<Map<String, String>?> _cargarEmpresaVinculada() async {
  try {
    if (!supabaseRest.isConfigured) {
      return null;
    }

    final user = AppAuth.instance.currentUser;
    final candidatos = [
      user?.email.toLowerCase().trim(),
      user?.uid,
    ].whereType<String>().where((id) => id.isNotEmpty).toSet();

    for (final identificador in candidatos) {
      final relaciones = await supabaseRest.select(
        'usuarios_empresas',
        filters: {'id': SupabaseConfig.eq(identificador)},
        limit: 1,
      );

      final empresaKey = relaciones.isEmpty
          ? null
          : (relaciones.first['empresa_key'] ?? relaciones.first['empresaKey'])
                ?.toString()
                .trim();

      if (empresaKey != null && empresaKey.isNotEmpty) {
        final empresas = await supabaseRest.select(
          'empresas',
          filters: {'id': SupabaseConfig.eq(empresaKey)},
          limit: 1,
        );

        if (empresas.isNotEmpty) {
          return empresas.first.map(
            (key, value) => MapEntry(key, value?.toString() ?? ''),
          );
        }
      }
    }

    final empresas = await supabaseRest.select('empresas', limit: 1);
    if (empresas.isNotEmpty) {
      return empresas.first.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      );
    }
  } catch (error) {
    debugPrint('Error al cargar la empresa desde Supabase: $error');
  }

  return null;
}

class _RutInputFormatter extends TextInputFormatter {
  static final _caracteresValidos = RegExp(r'[^0-9kK]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final limpio = newValue.text
        .replaceAll(_caracteresValidos, '')
        .toUpperCase();

    if (limpio.isEmpty) {
      return newValue.copyWith(text: '');
    }

    final limitado = limpio.length > 9 ? limpio.substring(0, 9) : limpio;
    final formateado = _formatearRut(limitado);

    return TextEditingValue(
      text: formateado,
      selection: TextSelection.collapsed(offset: formateado.length),
    );
  }

  String _formatearRut(String valor) {
    if (valor.length <= 1) {
      return valor;
    }

    final cuerpo = valor.substring(0, valor.length - 1);
    final digitoVerificador = valor.substring(valor.length - 1);
    final grupos = <String>[];

    for (var fin = cuerpo.length; fin > 0; fin -= 3) {
      final inicio = fin - 3 < 0 ? 0 : fin - 3;
      grupos.insert(0, cuerpo.substring(inicio, fin));
    }

    return '${grupos.join('.')}-$digitoVerificador';
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    final auth = AppAuth.instance;
    await auth.setPersistence(Persistence.none);
    await auth.signOut();
  }
  await appSettingsService.cargar();
  runApp(const RuteandoApp());
}

class RuteandoApp extends StatefulWidget {
  const RuteandoApp({super.key});

  @override
  State<RuteandoApp> createState() => _RuteandoAppState();
}

class _RuteandoAppState extends State<RuteandoApp> {
  final ValueNotifier<String?> _rutaActualNotifier = ValueNotifier<String?>(
    '/login',
  );
  late final _FondoRutaObserver _fondoRutaObserver;
  final _navegador = GlobalKey<NavigatorState>();
  StreamSubscription<void>? _sesionExpirada;

  @override
  void initState() {
    super.initState();
    _fondoRutaObserver = _FondoRutaObserver(_rutaActualNotifier);
    appSettingsService.addListener(_actualizarConfiguracion);
    _sesionExpirada = supabaseAuth.sesionExpirada.listen((_) {
      _navegador.currentState?.pushNamedAndRemoveUntil(
        '/login',
        (route) => false,
      );
    });
  }

  @override
  void dispose() {
    appSettingsService.removeListener(_actualizarConfiguracion);
    _sesionExpirada?.cancel();
    _fondoRutaObserver.dispose();
    _rutaActualNotifier.dispose();
    super.dispose();
  }

  void _actualizarConfiguracion() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = appSettingsService.value;
    return MaterialApp(
      title: 'Ruteando',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: azulActiva,
          primary: azulActiva,
        ),
        fontFamily: 'NotoSans',
        fontFamilyFallback: const ['NotoSansSymbols2'],
        scaffoldBackgroundColor: Colors.transparent,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          color: Color(0xFFF8FCFF),
          surfaceTintColor: Colors.transparent,
          elevation: 2,
          shadowColor: Color(0x33000000),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFFF8FCFF),
            foregroundColor: const Color(0xFF1F445F),
            side: const BorderSide(color: Color(0xFF2E5C7D)),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFFF5F9FC),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          labelStyle: TextStyle(color: Color(0xFF343E45)),
          hintStyle: TextStyle(color: Color(0xFF666E74)),
          floatingLabelStyle: TextStyle(
            color: Color(0xFF2E5C7D),
            fontWeight: FontWeight.w600,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF858E95)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF858E95)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF2E5C7D), width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFFC62828)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFFC62828), width: 2),
          ),
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: azulActiva,
          brightness: Brightness.dark,
        ),
        fontFamily: 'NotoSans',
        fontFamilyFallback: const ['NotoSansSymbols2'],
        scaffoldBackgroundColor: Colors.transparent,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          color: Color(0xFF161C21),
          surfaceTintColor: Colors.transparent,
          elevation: 2,
          shadowColor: Color(0x66000000),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFF161C21),
            foregroundColor: const Color(0xFFDAE2E8),
            side: const BorderSide(color: Color(0xFF86B6D8)),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFF161C21),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          labelStyle: TextStyle(color: Color(0xFFDAE2E8)),
          hintStyle: TextStyle(color: Color(0xFFAAB4BB)),
          floatingLabelStyle: TextStyle(
            color: Color(0xFF86B6D8),
            fontWeight: FontWeight.w600,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF6D7880)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF6D7880)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF86B6D8), width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFFFF8A80)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFFFF8A80), width: 2),
          ),
        ),
      ),
      // StreamBuilder escucha automáticamente si Supabase Auth tiene un usuario activo
      navigatorKey: _navegador,
      navigatorObservers: [_fondoRutaObserver],
      routes: {
        '/login': (context) => const PantallaLogin(),
        '/inicio': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaPrincipal()),
        '/repartidores': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaConductores()),
        '/rutas': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaRuta()),
        '/inventario': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaInventario()),
        // La empresa recibe su cuenta de administrador: ya no se registra.
        '/empresa': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaPrincipal()),
        '/pedidos': _pantallaPedidosAdmin,
        '/reportes': (context) => PantallaProtegidaAdmin(
          pantalla: PantallaReportes(
            repositorio: SupabasePedidosRepository(),
            cargarVendedores: cargarRepartidoresAsignables,
            drawer: _buildMenuDrawer(context, currentRoute: '/reportes'),
            actions: _accionesAdmin(context),
          ),
        ),
        // Pantallas antiguas que ahora son parte de Pedidos: los enlaces
        // guardados siguen funcionando.
        '/ubicaciones': _pantallaPedidosAdmin,
        '/monitoreo-entregas': _pantallaPedidosAdmin,
        '/asignacion-rutas': _pantallaPedidosAdmin,
        '/clientes': (context) => PantallaProtegidaAdmin(
          pantalla: PantallaClientes(
            repositorio: SupabasePedidosRepository(),
            drawer: _buildMenuDrawer(context, currentRoute: '/clientes'),
            actions: _accionesAdmin(context),
          ),
        ),
        '/mis-pedidos': _pantallaVendedor,
        '/mi-ruta': _pantallaVendedor,
        '/estado-entregas': _pantallaVendedor,
      },
      home: const _AuthGate(),
      builder: (context, child) {
        return ValueListenableBuilder<String?>(
          valueListenable: _rutaActualNotifier,
          builder: (context, rutaActual, _) {
            return _FondoGlobalApp(
              rutaActual: rutaActual,
              child: child ?? const SizedBox.shrink(),
            );
          },
        );
      },
    );
  }
}

class _FondoRutaObserver extends NavigatorObserver {
  _FondoRutaObserver(this.rutaActualNotifier);

  final ValueNotifier<String?> rutaActualNotifier;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
  }

  void _actualizarRuta(Route<dynamic>? route) {
    final nombre = route?.settings.name;
    if (nombre != null &&
        nombre.isNotEmpty &&
        nombre != rutaActualNotifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed || nombre == rutaActualNotifier.value) {
          return;
        }

        rutaActualNotifier.value = nombre;
      });
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _actualizarRuta(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _actualizarRuta(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _actualizarRuta(previousRoute);
    super.didPop(route, previousRoute);
  }
}

class _FondoGlobalApp extends StatelessWidget {
  const _FondoGlobalApp({required this.child, required this.rutaActual});

  final Widget child;
  final String? rutaActual;

  static const String _fondoPorDefecto = 'imagenes/monitoreo-entregas.png';

  static const Map<String, String> _fondosPorRuta = {
    '/login': 'imagenes/login.png',
    '/repartidores': 'imagenes/repartidores.png',
    '/inventario': 'imagenes/inventario.png',
    '/perfil': 'imagenes/perfil.png',
  };

  @override
  Widget build(BuildContext context) {
    final fondo = _fondosPorRuta[rutaActual] ?? _fondoPorDefecto;
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: AssetImage(fondo),
              fit: BoxFit.cover,
              alignment: Alignment.center,
            ),
          ),
        ),
        if (isDark) ColoredBox(color: Colors.black.withValues(alpha: 0.48)),
        child,
      ],
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  String? _uidCargado;
  Future<_EstadoSesion>? _estadoSesionFuture;

  Future<_EstadoSesion> _estadoSesion(User user) {
    if (_uidCargado != user.uid || _estadoSesionFuture == null) {
      _uidCargado = user.uid;
      _estadoSesionFuture = _cargarEstadoSesion(user);
    }
    return _estadoSesionFuture!;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AppAuth.instance.authStateChanges(),
      initialData: AppAuth.instance.currentUser,
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null) {
          _uidCargado = null;
          _estadoSesionFuture = null;
          return const PantallaLogin();
        }

        return FutureBuilder<_EstadoSesion>(
          future: _estadoSesion(user),
          builder: (context, estadoSnapshot) {
            if (estadoSnapshot.connectionState == ConnectionState.waiting) {
              return const _PantallaCargaSesion(
                mensaje: 'Preparando tu cuenta...',
              );
            }

            final estado =
                estadoSnapshot.data ?? const _EstadoSesion.conError();

            if (estado.error) {
              return _PantallaErrorSesion(
                reintentar: () => setState(() => _estadoSesionFuture = null),
              );
            }

            if (estado.cuentaDeshabilitada) {
              return const PantallaCuentaDeshabilitada();
            }

            if (estado.rol == RolUsuario.repartidor) {
              return estado.debeCambiarContrasena
                  ? const PantallaCambioContrasenaObligatorio()
                  : _pantallaVendedor(context);
            }

            return const PantallaPrincipal();
          },
        );
      },
    );
  }
}

class _PantallaErrorSesion extends StatelessWidget {
  const _PantallaErrorSesion({required this.reintentar});

  final VoidCallback reintentar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, size: 56),
              const SizedBox(height: 16),
              const Text(
                'No se pudo cargar tu cuenta. Revisa la conexion.',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: reintentar,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
              TextButton(
                onPressed: () => AppAuth.instance.signOut(),
                child: const Text('Cerrar sesion'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PantallaCargaSesion extends StatelessWidget {
  const _PantallaCargaSesion({required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(mensaje, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class PantallaProtegidaAdmin extends StatelessWidget {
  const PantallaProtegidaAdmin({super.key, required this.pantalla});

  final Widget pantalla;

  @override
  Widget build(BuildContext context) {
    final user = AppAuth.instance.currentUser;
    if (user == null) {
      return const PantallaLogin();
    }

    return FutureBuilder<RolUsuario>(
      future: cargarRolUsuario(user: user),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return _PantallaErrorSesion(
            reintentar: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => PantallaProtegidaAdmin(pantalla: pantalla),
              ),
            ),
          );
        }

        final rol = snapshot.data ?? RolUsuario.repartidor;
        return puedeAdministrar(rol) ? pantalla : _pantallaVendedor(context);
      },
    );
  }
}

Widget _buildMenuDrawer(BuildContext context, {String? currentRoute}) {
  return AppMenuDrawer(currentRoute: currentRoute);
}

List<Widget> _accionesPerfil(BuildContext context) {
  return const [MenuPerfilAppBar()];
}

List<Widget> _accionesAdmin(BuildContext context) {
  return [CampanaNotificacionesAdmin(), ..._accionesPerfil(context)];
}

/// Pedidos, repartidores en ruta y donde va cada uno.
Widget _pantallaPedidosAdmin(BuildContext context) => PantallaProtegidaAdmin(
  pantalla: PantallaPedidosAdmin(
    repositorio: SupabasePedidosRepository(),
    cargarVendedores: cargarRepartidoresAsignables,
    drawer: _buildMenuDrawer(context, currentRoute: '/pedidos'),
    actions: _accionesAdmin(context),
  ),
);

Widget _pantallaVendedor(BuildContext context) {
  final correo = supabaseAuth.currentUser?.email.toLowerCase().trim() ?? '';
  return PantallaVendedor(
    // Sin señal las ventas quedan en el telefono y se envian despues.
    repositorio: RepositorioConCola(
      SupabasePedidosRepository(),
      vendedorEmail: correo,
    ),
    vendedorEmail: correo,
    nombre: nombreUsuarioActual(),
    drawer: _buildMenuDrawer(context, currentRoute: '/mis-pedidos'),
    actions: _accionesPerfil(context),
  );
}

// ==========================================
// PANTALLA PRINCIPAL CON MENU HAMBURGUESA
// ==========================================
