import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'menu_drawer.dart';
import 'models/producto_inventario.dart';
import 'persistencia_rutas.dart';
import 'pantalla_ruta.dart';
import 'pantalla_asignacion_ruta.dart';
import 'roles.dart';
import 'pantalla_monitoreo_entregas.dart';
import 'pantalla_inventario.dart';
import 'pantalla_pedidos_admin.dart';
import 'pantalla_vendedor.dart';
import 'services/pedidos_service.dart';
import 'perfil_usuario.dart';
import 'services/app_settings_service.dart';
import 'services/inventario_service.dart';
import 'services/notificaciones_service.dart';
import 'services/supabase_auth_service.dart';
import 'services/supabase_auth_compat.dart';
import 'services/supabase_rest_service.dart';
import 'widgets/campana_notificaciones_admin.dart';
import 'widgets/menu_perfil_appbar.dart';
import 'widgets/telefono_form_field.dart';
import 'web_focus_helper.dart'
    if (dart.library.html) 'web_focus_helper_web.dart';
import 'dart:ui' as ui;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'cierre_sesion.dart';
import 'directions_service.dart'
    if (dart.library.js) 'directions_service_web.dart';

String _empresaUsuarioKey() => empresaUsuarioKey();

class _EstadoSesion {
  const _EstadoSesion({
    required this.rol,
    required this.debeCambiarContrasena,
    required this.cuentaDeshabilitada,
  });

  final RolUsuario rol;
  final bool debeCambiarContrasena;
  final bool cuentaDeshabilitada;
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
    return const _EstadoSesion(
      rol: RolUsuario.repartidor,
      debeCambiarContrasena: false,
      cuentaDeshabilitada: false,
    );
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

Future<void> _guardarEmpresaVinculada(Map<String, String> empresa) async {
  try {
    if (!supabaseRest.isConfigured) {
      return;
    }

    final user = AppAuth.instance.currentUser;
    final email = user?.email.toLowerCase().trim();
    final uid = user?.uid;
    final rut = empresa['rut']?.trim();
    final empresaKey = rut != null && rut.isNotEmpty
        ? rut
        : (email?.isNotEmpty == true
              ? email!
              : uid ?? DateTime.now().microsecondsSinceEpoch.toString());

    await supabaseRest.upsert('empresas', {
      'id': empresaKey,
      ...empresa,
      'actualizado': DateTime.now().toIso8601String(),
    }, onConflict: 'id');

    final identificadores = [
      email,
      uid,
    ].whereType<String>().where((id) => id.isNotEmpty).toSet();

    for (final identificador in identificadores) {
      await supabaseRest.upsert('usuarios_empresas', {
        'id': identificador,
        'empresa_key': empresaKey,
        'actualizado': DateTime.now().toIso8601String(),
      }, onConflict: 'id');
    }
  } catch (error) {
    debugPrint('Error al guardar la empresa en Supabase: $error');
  }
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
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        fontFamily: 'NotoSans',
        fontFamilyFallback: const ['NotoSansSymbols2'],
        scaffoldBackgroundColor: Colors.transparent,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          color: Color(0xFFFCFFF8),
          surfaceTintColor: Colors.transparent,
          elevation: 2,
          shadowColor: Color(0x33000000),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFFFCFFF8),
            foregroundColor: const Color(0xFF1F5F25),
            side: const BorderSide(color: Color(0xFF2E7D32)),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFFF8FCF5),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          labelStyle: TextStyle(color: Color(0xFF344536)),
          hintStyle: TextStyle(color: Color(0xFF667468)),
          floatingLabelStyle: TextStyle(
            color: Color(0xFF2E7D32),
            fontWeight: FontWeight.w600,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF879585)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF879585)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF2E7D32), width: 2),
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
          seedColor: Colors.green,
          brightness: Brightness.dark,
        ),
        fontFamily: 'NotoSans',
        fontFamilyFallback: const ['NotoSansSymbols2'],
        scaffoldBackgroundColor: Colors.transparent,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          color: Color(0xFF172116),
          surfaceTintColor: Colors.transparent,
          elevation: 2,
          shadowColor: Color(0x66000000),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFF172116),
            foregroundColor: const Color(0xFFDDE8DA),
            side: const BorderSide(color: Color(0xFF86D889)),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFF172116),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          labelStyle: TextStyle(color: Color(0xFFDDE8DA)),
          hintStyle: TextStyle(color: Color(0xFFAEBBAA)),
          floatingLabelStyle: TextStyle(
            color: Color(0xFF86D889),
            fontWeight: FontWeight.w600,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF6F806D)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF6F806D)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: Color(0xFF86D889), width: 2),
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
        '/asignacion-rutas': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaAsignacionRuta()),
        '/monitoreo-entregas': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaMonitoreoEntregas()),
        '/inventario': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaInventario()),
        '/empresa': (context) =>
            const PantallaProtegidaAdmin(pantalla: PantallaRegistroEmpresa()),
        '/pedidos': (context) => PantallaProtegidaAdmin(
          pantalla: PantallaPedidosAdmin(
            repositorio: SupabasePedidosRepository(),
            cargarVendedores: cargarRepartidoresAsignables,
            drawer: _buildMenuDrawer(context, currentRoute: '/pedidos'),
            actions: _accionesAdmin(context),
          ),
        ),
        '/mis-pedidos': (context) => _pantallaVendedor(context),
        '/mi-ruta': (context) => const PantallaRutaAsignada(),
        '/estado-entregas': (context) => const PantallaEstadoEntregas(),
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
    '/empresa': 'imagenes/empresas.png',
    '/inventario': 'imagenes/inventario.png',
    '/asignacion-rutas': 'imagenes/asignacion-rutas.png',
    '/monitoreo-entregas': 'imagenes/monitoreo-entregas.png',
    '/perfil': 'imagenes/perfil.png',
    '/estado-entregas': 'imagenes/perfil.png',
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
                estadoSnapshot.data ??
                const _EstadoSesion(
                  rol: RolUsuario.repartidor,
                  debeCambiarContrasena: false,
                  cuentaDeshabilitada: false,
                );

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

Widget _pantallaVendedor(BuildContext context) {
  return PantallaVendedor(
    repositorio: SupabasePedidosRepository(),
    vendedorEmail: supabaseAuth.currentUser?.email.toLowerCase().trim() ?? '',
    nombre: nombreUsuarioActual(),
    drawer: _buildMenuDrawer(context, currentRoute: '/mis-pedidos'),
    actions: _accionesPerfil(context),
  );
}

// ==========================================
// PANTALLA PRINCIPAL CON MENU HAMBURGUESA
// ==========================================
class PantallaPrincipal extends StatefulWidget {
  const PantallaPrincipal({super.key});

  @override
  State<PantallaPrincipal> createState() => _PantallaPrincipalState();
}

class _PantallaPrincipalState extends State<PantallaPrincipal> {
  late Future<Map<String, String>?> _empresaFuture;
  late Future<_DashboardResumen> _resumenFuture;

  @override
  void initState() {
    super.initState();
    _empresaFuture = _cargarEmpresaVinculada();
    _resumenFuture = _DashboardResumen.cargar(_empresaFuture);
  }

  void _abrirRutaInicio(BuildContext context, String routeName) {
    liberarFocoPlataforma();
    if (routeName == '/inicio') {
      return;
    }
    Navigator.of(context).pushReplacementNamed(routeName);
  }

  void _abrirConductores(BuildContext context) {
    liberarFocoPlataforma();
    Navigator.pop(context);
    Navigator.of(context).pushReplacementNamed('/repartidores');
  }

  void _abrirRutas(BuildContext context) {
    liberarFocoPlataforma();
    Navigator.pop(context);
    Navigator.of(context).pushReplacementNamed('/rutas');
  }

  Future<void> _abrirRegistroEmpresa(BuildContext context) async {
    liberarFocoPlataforma();
    Navigator.pop(context);
    await Navigator.of(context).pushReplacementNamed('/empresa');
  }

  @override
  Widget build(BuildContext context) {
    final esLayoutAmplio = MediaQuery.sizeOf(context).width >= 760;
    final anchoPantalla = MediaQuery.sizeOf(context).width;
    final anchoSidebar = (anchoPantalla * 0.21).clamp(230.0, 286.0);
    final contenido = _InicioDashboardContent(
      empresaFuture: _empresaFuture,
      resumenFuture: _resumenFuture,
      onAbrirRuta: (routeName) => _abrirRutaInicio(context, routeName),
    );

    if (esLayoutAmplio) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Row(
          children: [
            _InicioSidebar(
              width: anchoSidebar,
              onAbrirRuta: (routeName) => _abrirRutaInicio(context, routeName),
            ),
            Expanded(
              child: Column(
                children: [
                  _InicioTopBar(actions: _accionesAdmin(context)),
                  Expanded(child: contenido),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      onDrawerChanged: (isOpened) {
        if (isOpened) {
          liberarFocoPlataforma();
        }
      },
      appBar: AppBar(
        title: const Text('Ruteando'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: _accionesAdmin(context),
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              DrawerHeader(
                margin: EdgeInsets.zero,
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: Colors.green[100],
                      child: Icon(
                        Icons.local_shipping,
                        color: Colors.green[800],
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'Bienvenido, ${nombreUsuarioActual()}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Inicio'),
                onTap: () {
                  liberarFocoPlataforma();
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Pedidos'),
                onTap: () {
                  Navigator.pop(context);
                  _abrirRutaInicio(context, '/pedidos');
                },
              ),
              ListTile(
                leading: const Icon(Icons.alt_route),
                title: const Text('Rutas'),
                onTap: () => _abrirRutas(context),
              ),
              ListTile(
                leading: const Icon(Icons.assignment_outlined),
                title: const Text('Asignación de pedidos'),
                onTap: () {
                  liberarFocoPlataforma();
                  Navigator.pop(context);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(name: '/asignacion-rutas'),
                      builder: (context) => const PantallaAsignacionRuta(),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.monitor_heart_outlined),
                title: const Text('Monitoreo de Entregas'),
                onTap: () {
                  liberarFocoPlataforma();
                  Navigator.pop(context);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(
                        name: '/monitoreo-entregas',
                      ),
                      builder: (context) => const PantallaMonitoreoEntregas(),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.people_alt_outlined),
                title: const Text('Repartidores'),
                onTap: () => _abrirConductores(context),
              ),
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Inventario'),
                onTap: () {
                  liberarFocoPlataforma();
                  Navigator.pop(context);
                  Navigator.of(context).pushReplacementNamed('/inventario');
                },
              ),
              ListTile(
                leading: const Icon(Icons.business_outlined),
                title: const Text('Empresas'),
                onTap: () => _abrirRegistroEmpresa(context),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.local_shipping, size: 90, color: Colors.green[700]),
                const SizedBox(height: 24),
                Text(
                  'Bienvenido a Ruteando',
                  style: const TextStyle(
                    color: Color(0xFF1F2933),
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'Gestiona tus operaciones de reparto desde aquí',
                  style: const TextStyle(
                    fontSize: 16,
                    color: Color(0xFF3F4A3F),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FutureBuilder<Map<String, String>?>(
                  future: _empresaFuture,
                  builder: (context, snapshot) {
                    final empresa = snapshot.data;

                    if (empresa == null) {
                      return const SizedBox.shrink();
                    }

                    return _EmpresaVinculadaCard(empresa: empresa);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardResumen {
  const _DashboardResumen({
    required this.rutasActivas,
    required this.entregasEnCurso,
    required this.repartidoresActivos,
    required this.productosEnInventario,
    required this.empresasVinculadas,
  });

  final int rutasActivas;
  final int entregasEnCurso;
  final int repartidoresActivos;
  final int productosEnInventario;
  final int empresasVinculadas;

  static Future<_DashboardResumen> cargar(
    Future<Map<String, String>?> empresaFuture,
  ) async {
    var rutasActivas = 0;
    var entregasEnCurso = 0;
    var repartidoresActivos = 0;
    var productosEnInventario = 0;
    var empresasVinculadas = 0;

    try {
      final asignaciones = await cargarAsignacionesGlobales();
      rutasActivas = asignaciones.length;
      entregasEnCurso = asignaciones.where((asignacion) {
        final estado = asignacion['estadoRecorrido']
            ?.toString()
            .toLowerCase()
            .trim();
        return estado == null ||
            estado.isEmpty ||
            (!estado.contains('complet') && !estado.contains('entreg'));
      }).length;
    } catch (error) {
      debugPrint('No se pudo cargar resumen de rutas: $error');
    }

    try {
      repartidoresActivos = (await cargarRepartidoresAsignables()).length;
    } catch (error) {
      debugPrint('No se pudo cargar resumen de repartidores: $error');
    }

    try {
      final productos = await InventarioService().listarProductos();
      productosEnInventario = productos.fold<int>(
        0,
        (total, producto) => total + producto.stockActual,
      );
    } catch (error) {
      debugPrint('No se pudo cargar resumen de inventario: $error');
    }

    try {
      final empresas = await supabaseRest.select('empresas');
      empresasVinculadas = empresas.isNotEmpty
          ? empresas.length
          : (await empresaFuture) == null
          ? 0
          : 1;
    } catch (error) {
      debugPrint('No se pudo cargar resumen de empresas: $error');
    }

    return _DashboardResumen(
      rutasActivas: rutasActivas,
      entregasEnCurso: entregasEnCurso,
      repartidoresActivos: repartidoresActivos,
      productosEnInventario: productosEnInventario,
      empresasVinculadas: empresasVinculadas,
    );
  }
}

class _InicioTopBar extends StatelessWidget {
  const _InicioTopBar({required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF236E2B), Color(0xFF2E8B34)],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          const Text(
            'Ruteando',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Spacer(),
          ...actions,
        ],
      ),
    );
  }
}

class _InicioSidebar extends StatelessWidget {
  const _InicioSidebar({required this.onAbrirRuta, required this.width});

  final ValueChanged<String> onAbrirRuta;
  final double width;

  @override
  Widget build(BuildContext context) {
    final nombre = nombreUsuarioActual();
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF121A16), Color(0xFF0B100D)],
        ),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compacto = constraints.maxHeight < 620 || width < 255;
            final avatarRadius = compacto ? 28.0 : 34.0;
            final itemHeight = compacto ? 43.0 : 48.0;

            return Column(
              children: [
                CircleAvatar(
                  radius: avatarRadius,
                  backgroundColor: const Color(0xFFDDF2DE),
                  child: Icon(
                    Icons.local_shipping,
                    color: Colors.green[800],
                    size: compacto ? 28 : 34,
                  ),
                ),
                SizedBox(height: compacto ? 8 : 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'Bienvenido,\n$nombre',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compacto ? 16 : 18,
                      height: 1.22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SizedBox(height: compacto ? 5 : 8),
                Text(
                  'Administrador',
                  style: TextStyle(
                    color: const Color(0xFF8ED08F),
                    fontSize: compacto ? 13 : 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: compacto ? 14 : 22),
                const Divider(color: Color(0x35FFFFFF), height: 1),
                SizedBox(height: compacto ? 8 : 12),
                _InicioSidebarItem(
                  icon: Icons.home_outlined,
                  title: 'Inicio',
                  selected: true,
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/inicio'),
                ),
                _InicioSidebarItem(
                  icon: Icons.receipt_long_outlined,
                  title: 'Pedidos',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/pedidos'),
                ),
                _InicioSidebarItem(
                  icon: Icons.alt_route,
                  title: 'Rutas',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/rutas'),
                ),
                _InicioSidebarItem(
                  icon: Icons.assignment_outlined,
                  title: 'Asignacion de Ruta',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/asignacion-rutas'),
                ),
                _InicioSidebarItem(
                  icon: Icons.monitor_heart_outlined,
                  title: 'Monitoreo de Entregas',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/monitoreo-entregas'),
                ),
                _InicioSidebarItem(
                  icon: Icons.people_alt_outlined,
                  title: 'Repartidores',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/repartidores'),
                ),
                _InicioSidebarItem(
                  icon: Icons.inventory_2_outlined,
                  title: 'Inventario',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/inventario'),
                ),
                _InicioSidebarItem(
                  icon: Icons.business_outlined,
                  title: 'Empresas',
                  height: itemHeight,
                  compacto: compacto,
                  onTap: () => onAbrirRuta('/empresa'),
                ),
                const Spacer(),
                const Divider(color: Color(0x35FFFFFF), height: 1),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _InicioSidebarItem extends StatelessWidget {
  const _InicioSidebarItem({
    required this.icon,
    required this.title,
    required this.onTap,
    required this.height,
    required this.compacto,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final double height;
  final bool compacto;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: selected ? const Color(0xFF236E2B) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: height,
            padding: EdgeInsets.symmetric(horizontal: compacto ? 14 : 18),
            child: Row(
              children: [
                Icon(icon, color: Colors.white, size: compacto ? 20 : 23),
                SizedBox(width: compacto ? 12 : 16),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compacto ? 14 : 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InicioDashboardContent extends StatelessWidget {
  const _InicioDashboardContent({
    required this.empresaFuture,
    required this.resumenFuture,
    required this.onAbrirRuta,
  });

  final Future<Map<String, String>?> empresaFuture;
  final Future<_DashboardResumen> resumenFuture;
  final ValueChanged<String> onAbrirRuta;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth;
        final alto = constraints.maxHeight;
        final esCompacto = ancho < 720;
        final esEscritorio = MediaQuery.sizeOf(context).width >= 760;

        if (esEscritorio && alto.isFinite) {
          final altoTarjetas = alto < 520
              ? 126.0
              : alto < 650
              ? 150.0
              : 168.0;
          final altoHero = alto - altoTarjetas;

          return Column(
            children: [
              _InicioHero(
                empresaFuture: empresaFuture,
                esCompacto: esCompacto,
                altura: altoHero,
              ),
              SizedBox(
                height: altoTarjetas,
                child: _InicioAccesosRapidos(
                  resumenFuture: resumenFuture,
                  onAbrirRuta: onAbrirRuta,
                  compacto: alto < 650,
                ),
              ),
            ],
          );
        }

        return SingleChildScrollView(
          child: Column(
            children: [
              _InicioHero(empresaFuture: empresaFuture, esCompacto: esCompacto),
              _InicioAccesosRapidos(
                resumenFuture: resumenFuture,
                onAbrirRuta: onAbrirRuta,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InicioHero extends StatelessWidget {
  const _InicioHero({
    required this.empresaFuture,
    required this.esCompacto,
    this.altura,
  });

  final Future<Map<String, String>?> empresaFuture;
  final bool esCompacto;
  final double? altura;

  @override
  Widget build(BuildContext context) {
    final alto = altura ?? (esCompacto ? 560.0 : 645.0);
    final heroPequeno = alto < 380;

    return SizedBox(
      height: alto,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final altoReal = constraints.maxHeight;
          final pequeno = heroPequeno || altoReal < 380;
          final tituloTop = (altoReal * (pequeno ? 0.07 : 0.12))
              .clamp(18.0, 70.0)
              .toDouble();
          final minimoCard = tituloTop + (pequeno ? 112.0 : 138.0);
          final maximoCard = altoReal - (pequeno ? 126.0 : 150.0);
          final deseadoCard = altoReal * (pequeno ? 0.48 : 0.52);
          final cardTop = maximoCard > minimoCard
              ? deseadoCard.clamp(minimoCard, maximoCard).toDouble()
              : maximoCard.clamp(112.0, altoReal).toDouble();

          return Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'imagenes/monitoreo-entregas.png',
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0.28),
                      Colors.white.withValues(alpha: 0.02),
                      Colors.white.withValues(alpha: 0.18),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: esCompacto ? 40 : tituloTop,
                left: 24,
                right: 24,
                child: Column(
                  children: [
                    Icon(
                      Icons.local_shipping,
                      size: pequeno ? 42 : 56,
                      color: Colors.green[700],
                    ),
                    SizedBox(height: pequeno ? 6 : 10),
                    Text(
                      'Bienvenido a Ruteando',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFF1F2933),
                        fontSize: pequeno ? 24 : 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: pequeno ? 3 : 7),
                    Text(
                      'Gestiona tus operaciones de reparto desde aqui',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFF3F4A3F),
                        fontSize: pequeno ? 13 : 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: esCompacto ? 18 : 24,
                right: esCompacto ? 18 : 24,
                top: esCompacto ? 240 : cardTop,
                child: Center(
                  child: FutureBuilder<Map<String, String>?>(
                    future: empresaFuture,
                    builder: (context, snapshot) {
                      final empresa = snapshot.data;
                      if (empresa == null) {
                        return const SizedBox.shrink();
                      }
                      return ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: pequeno ? 420 : 450,
                        ),
                        child: _EmpresaVinculadaCard(empresa: empresa),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InicioAccesosRapidos extends StatelessWidget {
  const _InicioAccesosRapidos({
    required this.resumenFuture,
    required this.onAbrirRuta,
    this.compacto = false,
  });

  final Future<_DashboardResumen> resumenFuture;
  final ValueChanged<String> onAbrirRuta;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        compacto ? 18 : 24,
        compacto ? 12 : 18,
        compacto ? 18 : 24,
        compacto ? 12 : 18,
      ),
      color: const Color(0xFFF7F9F7),
      child: FutureBuilder<_DashboardResumen>(
        future: resumenFuture,
        builder: (context, snapshot) {
          final resumen =
              snapshot.data ??
              const _DashboardResumen(
                rutasActivas: 0,
                entregasEnCurso: 0,
                repartidoresActivos: 0,
                productosEnInventario: 0,
                empresasVinculadas: 0,
              );

          final tarjetas = [
            _ResumenDashboardCard(
              icon: Icons.route_outlined,
              titulo: 'Rutas activas',
              valor: resumen.rutasActivas,
              accion: 'Ver rutas',
              onTap: () => onAbrirRuta('/rutas'),
            ),
            _ResumenDashboardCard(
              icon: Icons.local_shipping,
              titulo: 'Entregas en curso',
              valor: resumen.entregasEnCurso,
              accion: 'Ver monitoreo',
              onTap: () => onAbrirRuta('/monitoreo-entregas'),
            ),
            _ResumenDashboardCard(
              icon: Icons.person,
              titulo: 'Repartidores activos',
              valor: resumen.repartidoresActivos,
              accion: 'Ver repartidores',
              onTap: () => onAbrirRuta('/repartidores'),
            ),
            _ResumenDashboardCard(
              icon: Icons.inventory_2_outlined,
              titulo: 'Productos en inventario',
              valor: resumen.productosEnInventario,
              accion: 'Ver inventario',
              onTap: () => onAbrirRuta('/inventario'),
            ),
            _ResumenDashboardCard(
              icon: Icons.business_outlined,
              titulo: 'Empresas vinculadas',
              valor: resumen.empresasVinculadas,
              accion: 'Ver empresas',
              onTap: () => onAbrirRuta('/empresa'),
            ),
          ];

          return SizedBox(
            height: compacto ? 114 : 132,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < tarjetas.length; index++) ...[
                  if (index > 0) SizedBox(width: compacto ? 10 : 14),
                  Expanded(child: tarjetas[index]),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ResumenDashboardCard extends StatelessWidget {
  const _ResumenDashboardCard({
    required this.icon,
    required this.titulo,
    required this.valor,
    required this.accion,
    required this.onTap,
  });

  final IconData icon;
  final String titulo;
  final int valor;
  final String accion;
  final VoidCallback onTap;

  String _formatearNumero(int numero) {
    return numero.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shadowColor: const Color(0x22000000),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compacto = constraints.maxWidth < 180;
            final iconSize = compacto ? 22.0 : 27.0;
            final avatarRadius = compacto ? 22.0 : 27.0;

            return Padding(
              padding: EdgeInsets.all(compacto ? 10 : 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: avatarRadius,
                        backgroundColor: const Color(0xFFDDF2DE),
                        child: Icon(
                          icon,
                          color: Colors.green[800],
                          size: iconSize,
                        ),
                      ),
                      SizedBox(width: compacto ? 8 : 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              titulo,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: const Color(0xFF4B5563),
                                fontSize: compacto ? 10 : 11,
                                fontWeight: FontWeight.w800,
                                height: 1.18,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _formatearNumero(valor),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: const Color(0xFF1F2933),
                                fontSize: compacto ? 19 : 22,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          accion,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.green[800],
                            fontSize: compacto ? 10 : 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: Colors.green[800],
                        size: 19,
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EmpresaVinculadaCard extends StatelessWidget {
  const _EmpresaVinculadaCard({required this.empresa});

  final Map<String, String> empresa;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.business_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Text(
                  'Empresa vinculada',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _DatoEmpresa(etiqueta: 'Nombre', valor: empresa['nombre'] ?? ''),
            _DatoEmpresa(etiqueta: 'RUT', valor: empresa['rut'] ?? ''),
            _DatoEmpresa(etiqueta: 'Correo', valor: empresa['correo'] ?? ''),
            _DatoEmpresa(
              etiqueta: 'Telefono',
              valor: empresa['telefono'] ?? '',
            ),
          ],
        ),
      ),
    );
  }
}

class _DatoEmpresa extends StatelessWidget {
  const _DatoEmpresa({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              etiqueta,
              style: TextStyle(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              valor.isEmpty ? 'No registrado' : valor,
              style: TextStyle(color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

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
  Map<String, String> _contrasenasVisibles = {};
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

  String _generarContrasenaTemporal(String nombre) {
    final nombreClave = nombre.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      '',
    );
    return '${nombreClave}123';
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

  Future<Map<String, String>> _cargarContrasenasVisibles(
    List<Map<String, String>> conductores,
  ) async {
    final contrasenas = <String, String>{};

    for (final conductor in conductores) {
      final correo = _normalizarCorreo(conductor['correo'] ?? '');
      if (correo.isEmpty) {
        continue;
      }

      try {
        final rows = await supabaseRest.select(
          'roles_usuarios',
          filters: {'id': SupabaseConfig.eq(correo)},
          limit: 1,
        );
        final visible = rows.isEmpty
            ? null
            : (rows.first['contrasenaTemporalVisible'] ??
                      rows.first['contrasena_temporal_visible'])
                  ?.toString();
        if (visible != null && visible.isNotEmpty) {
          contrasenas[correo] = visible;
        }
      } catch (_) {}
    }

    return contrasenas;
  }

  Future<void> _cargarDatos() async {
    final empresa = await _cargarEmpresaVinculada();
    final conductores = await cargarConductoresVinculados();
    final contrasenas = await _cargarContrasenasVisibles(conductores);

    if (!mounted) {
      return;
    }

    setState(() {
      _empresa = empresa;
      _conductores = conductores;
      _contrasenasVisibles = contrasenas;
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
    final contrasenaTemporal = _generarContrasenaTemporal(nombre);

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
      'contrasenaTemporal': contrasenaTemporal,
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
        await guardarCambioContrasenaRequerido(
          email: correo,
          contrasenaTemporal: contrasenaTemporal,
        );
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
      _contrasenasVisibles[correo] = contrasenaTemporal;
      _nombreController.clear();
      _rutController.clear();
      _correoController.clear();
      _telefonoController.text = TelefonoFormatter.paisPorDefecto.prefijo;
    });
    _mostrarMensajeExitoTemporal('Persona asociada correctamente a la empresa');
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
                      'contrasenaTemporal':
                          repartidor['contrasenaTemporal'] ??
                          _contrasenasVisibles[_normalizarCorreo(
                            repartidor['correo'] ?? '',
                          )] ??
                          '****',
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
      _contrasenasVisibles.remove(correo);
    });
    _mostrarMensajeExitoTemporal('Repartidor eliminado correctamente.');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Repartidores'),
        backgroundColor: Colors.green[800],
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
                        const Icon(
                          Icons.people_alt_outlined,
                          size: 72,
                          color: Colors.green,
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
                style: const TextStyle(
                  color: Colors.green,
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
              backgroundColor: Colors.green[700],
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
          final contrasenaVisible =
              _contrasenasVisibles[correo] ??
              conductor['contrasenaTemporal'] ??
              '****';
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Icon(Icons.person_outline, color: Colors.green),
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
                          'Rol: ${conductor['rol'] ?? RolUsuario.repartidor.valor}\n'
                          'Contrasena: $contrasenaVisible',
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

class PantallaRegistroEmpresa extends StatefulWidget {
  const PantallaRegistroEmpresa({super.key});

  @override
  State<PantallaRegistroEmpresa> createState() =>
      _PantallaRegistroEmpresaState();
}

class _PantallaRegistroEmpresaState extends State<PantallaRegistroEmpresa> {
  final _formKey = GlobalKey<FormState>();
  final _nombreController = TextEditingController();
  final _rutController = TextEditingController();
  final _correoController = TextEditingController();
  final _telefonoController = TextEditingController();

  Map<String, String>? _empresaGuardada;
  String? _mensajeError;
  String? _mensajeExito;
  bool _cargandoEmpresa = true;
  bool _editandoEmpresa = false;

  @override
  void initState() {
    super.initState();
    _cargarEmpresaRegistrada();
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _rutController.dispose();
    _correoController.dispose();
    _telefonoController.dispose();
    super.dispose();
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

  Future<void> _cargarEmpresaRegistrada() async {
    final empresa = await _cargarEmpresaVinculada();

    if (!mounted) {
      return;
    }

    setState(() {
      _cargandoEmpresa = false;
      _empresaGuardada = empresa;
      _editandoEmpresa = false;
      if (empresa == null) {
        return;
      }

      _nombreController.text = empresa['nombre'] ?? '';
      _rutController.text = empresa['rut'] ?? '';
      _correoController.text = empresa['correo'] ?? '';
      _telefonoController.text = TelefonoFormatter.formatearParaMostrar(
        empresa['telefono'] ?? '',
      );
    });
  }

  Future<void> _registrarEmpresa() async {
    if (!_formKey.currentState!.validate()) {
      setState(() {
        _mensajeError = 'Debe completar todos los campos obligatorios.';
        _mensajeExito = null;
      });
      return;
    }

    final empresa = {
      'nombre': _nombreController.text.trim(),
      'rut': _rutController.text.trim(),
      'correo': _correoController.text.trim(),
      'telefono': TelefonoFormatter.normalizar(_telefonoController.text),
    };

    await _guardarEmpresaVinculada(empresa);

    if (!mounted) {
      return;
    }

    setState(() {
      final esActualizacion = _empresaGuardada != null;
      _empresaGuardada = empresa;
      _editandoEmpresa = false;
      _mensajeError = null;
      _mensajeExito = esActualizacion
          ? 'Empresa actualizada correctamente.'
          : 'Empresa registrada correctamente.';
    });
  }

  void _editarEmpresa() {
    setState(() {
      _editandoEmpresa = true;
      _mensajeError = null;
      _mensajeExito = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mostrarFormulario = _empresaGuardada == null || _editandoEmpresa;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro de empresa'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: _accionesAdmin(context),
      ),
      drawer: _buildMenuDrawer(context, currentRoute: '/empresa'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _cargandoEmpresa
                  ? const Center(child: CircularProgressIndicator())
                  : mostrarFormulario
                  ? _buildFormularioEmpresa()
                  : _buildEmpresaRegistrada(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpresaRegistrada() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.business_outlined, size: 72, color: Colors.green),
        const SizedBox(height: 24),
        _EmpresaVinculadaCard(empresa: _empresaGuardada!),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _editarEmpresa,
          icon: const Icon(Icons.edit_outlined),
          label: const Text(
            'Editar informacion',
            style: TextStyle(fontSize: 16),
          ),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            backgroundColor: Colors.green[700],
          ),
        ),
      ],
    );
  }

  Widget _buildFormularioEmpresa() {
    final esEdicion = _empresaGuardada != null;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.business_outlined, size: 72, color: Colors.green),
          const SizedBox(height: 24),
          Text(
            esEdicion ? 'Editar empresa' : 'Datos de la empresa',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _nombreController,
            decoration: const InputDecoration(
              labelText: 'Nombre de empresa',
              prefixIcon: Icon(Icons.apartment),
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
              labelText: 'Correo de contacto',
              prefixIcon: Icon(Icons.email_outlined),
            ),
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            validator: _validarCorreo,
          ),
          const SizedBox(height: 16),
          TelefonoFormField(
            controller: _telefonoController,
            labelText: 'Telefono de contacto',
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
                style: const TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          FilledButton.icon(
            onPressed: _registrarEmpresa,
            icon: const Icon(Icons.save_outlined),
            label: Text(
              esEdicion ? 'Guardar cambios' : 'Registrar empresa',
              style: const TextStyle(fontSize: 16),
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Colors.green[700],
            ),
          ),
        ],
      ),
    );
  }
}

class PantallaEstadoEntregas extends StatefulWidget {
  const PantallaEstadoEntregas({super.key});

  @override
  State<PantallaEstadoEntregas> createState() => _PantallaEstadoEntregasState();
}

class _PantallaEstadoEntregasState extends State<PantallaEstadoEntregas> {
  late Future<List<Map<String, dynamic>>> _historialFuture;
  Map<String, ProductoInventario> _productosPorId = {};

  @override
  void initState() {
    super.initState();
    _historialFuture = _cargarHistorial();
  }

  String get _driverEmail {
    try {
      return AppAuth.instance.currentUser?.email.toLowerCase().trim() ??
          'local';
    } catch (_) {
      return 'local';
    }
  }

  Future<List<Map<String, dynamic>>> _cargarHistorial() async {
    final email = _driverEmail;
    final historial = await cargarHistorialRutasTerminadas();
    try {
      final productos = await InventarioService().listarProductos();
      _productosPorId = {
        for (final producto in productos)
          if (producto.id.isNotEmpty) producto.id: producto,
      };
    } catch (_) {
      _productosPorId = {};
    }
    final filtrado = historial.where((ruta) {
      final repartidorEmail = ruta['repartidorEmail']
          ?.toString()
          .toLowerCase()
          .trim();
      return repartidorEmail == email;
    }).toList();

    filtrado.sort((a, b) {
      final fechaA = _leerFechaHistorial(a);
      final fechaB = _leerFechaHistorial(b);
      return fechaB.compareTo(fechaA);
    });

    return filtrado;
  }

  Future<void> _recargar() async {
    setState(() => _historialFuture = _cargarHistorial());
    await _historialFuture;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Estado de entregas'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: _accionesPerfil(context),
      ),
      drawer: _buildMenuDrawer(context, currentRoute: '/estado-entregas'),
      body: RefreshIndicator(
        onRefresh: _recargar,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _historialFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            if (snapshot.hasError) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  _EstadoEntregaVacio(
                    icon: Icons.error_outline,
                    titulo: 'No se pudo cargar el historial',
                    mensaje: snapshot.error.toString(),
                  ),
                ],
              );
            }

            final historial = snapshot.data ?? const <Map<String, dynamic>>[];
            if (historial.isEmpty) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: const [
                  _EstadoEntregaVacio(
                    icon: Icons.fact_check_outlined,
                    titulo: 'Sin entregas registradas',
                    mensaje:
                        'Cuando completes rutas, apareceran en este historial.',
                  ),
                ],
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: historial.length + 1,
              separatorBuilder: (_, index) => index == 0
                  ? const SizedBox(height: 12)
                  : const SizedBox(height: 10),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    'Historial de rutas realizadas',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.bold,
                    ),
                  );
                }

                return _EntregaHistorialCard(
                  ruta: historial[index - 1],
                  productosPorId: _productosPorId,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _EntregaHistorialCard extends StatelessWidget {
  const _EntregaHistorialCard({
    required this.ruta,
    required this.productosPorId,
  });

  final Map<String, dynamic> ruta;
  final Map<String, ProductoInventario> productosPorId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final origen = ruta['origen']?.toString() ?? 'Origen no registrado';
    final paradas = ruta['paradas'] as List? ?? const [];
    final destino = paradas.isNotEmpty && paradas.last is Map
        ? (paradas.last as Map)['texto']?.toString() ?? 'Destino no registrado'
        : 'Destino no registrado';
    final entregadas = paradas.where((parada) {
      return parada is Map && parada['estado']?.toString() == 'Entregado';
    }).length;
    final totalProductos = paradas.fold<int>(0, (total, parada) {
      if (parada is! Map) {
        return total;
      }

      return total + _cantidadProductosParada(parada);
    });

    return Card(
      color: Theme.of(context).cardTheme.color,
      surfaceTintColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.onPrimaryContainer,
                  child: const Icon(Icons.route_outlined),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        destino,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Completada: ${_formatearFechaHistorial(ruta['fechaCompletado'])}',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _EntregaDato(icon: Icons.trip_origin, texto: 'Origen: $origen'),
            _EntregaDato(
              icon: Icons.location_on_outlined,
              texto: 'Destino: $destino',
            ),
            _EntregaDato(
              icon: Icons.play_circle_outline,
              texto: 'Inicio: ${_formatearFechaHistorial(ruta['fechaInicio'])}',
            ),
            _EntregaDato(
              icon: Icons.flag_circle_outlined,
              texto:
                  'Termino: ${_formatearFechaHistorial(ruta['fechaCompletado'])}',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  avatar: const Icon(Icons.pin_drop_outlined, size: 16),
                  label: Text('${paradas.length} paradas'),
                ),
                Chip(
                  avatar: const Icon(Icons.check_circle_outline, size: 16),
                  label: Text('$entregadas entregadas'),
                ),
                Chip(
                  avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: Text('$totalProductos productos'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 4),
                iconColor: colors.onSurface,
                collapsedIconColor: colors.onSurfaceVariant,
                title: Text(
                  'Ver detalle de paradas',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                children: paradas.asMap().entries.map((entry) {
                  final parada = entry.value;
                  if (parada is! Map) {
                    return const SizedBox.shrink();
                  }

                  return _ParadaHistorialDetalle(
                    index: entry.key,
                    parada: Map<String, dynamic>.from(parada),
                    productosPorId: productosPorId,
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _cantidadProductosParada(Map parada) {
    final mercaderia = parada['mercaderia'];
    if (mercaderia is! List) {
      return 0;
    }

    return mercaderia.fold<int>(0, (total, item) {
      if (item is! Map) {
        return total;
      }

      final cantidad = item['cantidad'];
      if (cantidad is int) {
        return total + cantidad;
      }

      if (cantidad is num) {
        return total + cantidad.toInt();
      }

      return total + (int.tryParse(cantidad?.toString() ?? '') ?? 0);
    });
  }
}

class _ParadaHistorialDetalle extends StatelessWidget {
  const _ParadaHistorialDetalle({
    required this.index,
    required this.parada,
    required this.productosPorId,
  });

  final int index;
  final Map<String, dynamic> parada;
  final Map<String, ProductoInventario> productosPorId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final texto = parada['texto']?.toString() ?? 'Parada sin direccion';
    final estado = parada['estado']?.toString() ?? 'Pendiente';
    final mercaderia = _leerMercaderiaParada(parada);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      texto,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Estado: $estado',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    if (parada['fechaEntrega'] != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Entregada: ${_formatearFechaHistorial(parada['fechaEntrega'])}',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (mercaderia.isEmpty)
            Text(
              'Sin productos registrados en esta parada',
              style: TextStyle(color: colors.onSurfaceVariant),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: mercaderia.map((item) {
                final productoId = item['productoId']?.toString() ?? '';
                final producto =
                    productosPorId[productoId]?.nombre ??
                    item['productoNombre']?.toString() ??
                    'Producto';
                final cantidad = item['cantidad']?.toString() ?? '0';
                final unidad =
                    productosPorId[productoId]?.unidad ??
                    item['unidad']?.toString() ??
                    '';

                return Chip(
                  avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: Text('$producto: $cantidad $unidad'.trim()),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _leerMercaderiaParada(
    Map<String, dynamic> parada,
  ) {
    final mercaderia = parada['mercaderia'];
    if (mercaderia is! List) {
      return const [];
    }

    return mercaderia
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }
}

class _EntregaDato extends StatelessWidget {
  const _EntregaDato({required this.icon, required this.texto});

  final IconData icon;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(texto, style: TextStyle(color: colors.onSurface)),
          ),
        ],
      ),
    );
  }
}

class _EstadoEntregaVacio extends StatelessWidget {
  const _EstadoEntregaVacio({
    required this.icon,
    required this.titulo,
    required this.mensaje,
  });

  final IconData icon;
  final String titulo;
  final String mensaje;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 360),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 72, color: colors.onSurfaceVariant),
            const SizedBox(height: 18),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              mensaje,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

DateTime _leerFechaHistorial(Map<String, dynamic> ruta) {
  return DateTime.tryParse(
        ruta['fechaCompletado']?.toString() ??
            ruta['fechaAsignacion']?.toString() ??
            ruta['fechaInicio']?.toString() ??
            '',
      ) ??
      DateTime.fromMillisecondsSinceEpoch(0);
}

String _formatearFechaHistorial(dynamic valor) {
  final fecha = DateTime.tryParse(valor?.toString() ?? '');
  if (fecha == null) {
    return 'No registrada';
  }

  String dosDigitos(int numero) => numero.toString().padLeft(2, '0');
  return '${dosDigitos(fecha.day)}/${dosDigitos(fecha.month)}/${fecha.year} '
      '${dosDigitos(fecha.hour)}:${dosDigitos(fecha.minute)}';
}

class PantallaRutaAsignada extends StatefulWidget {
  const PantallaRutaAsignada({super.key});

  @override
  State<PantallaRutaAsignada> createState() => _PantallaRutaAsignadaState();
}

class _PantallaRutaAsignadaState extends State<PantallaRutaAsignada> {
  Map<String, dynamic>? _rutaAsignada;
  Map<String, dynamic>? _notificacionRuta;
  StreamSubscription<Map<String, dynamic>?>? _rutaAsignadaSubscription;
  bool _cargando = true;

  // Nuevas variables para el Mapa Interactivo
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  GoogleMapController? _mapController;
  bool _cargandoMapa = false;
  bool _mapGesturesEnabled = true;
  List<LatLng> _puntosParadasMapa = [];
  LatLng? _puntoDestinoMapa;

  String get _driverEmail {
    try {
      final user = AppAuth.instance.currentUser;
      return user?.email ?? 'local';
    } catch (_) {
      return 'local';
    }
  }

  @override
  void initState() {
    super.initState();
    _escucharRutaAsignada();
    _cargarRuta();
  }

  @override
  void dispose() {
    _rutaAsignadaSubscription?.cancel();
    super.dispose();
  }

  // Generador de Marcadores Numerados
  // Generador de Marcadores Numerados (Tamaño ajustado)
  Future<BitmapDescriptor> _crearMarcadorNumerado(
    int numero,
    Color color,
  ) async {
    final ui.PictureRecorder pictureRecorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(pictureRecorder);

    // Reducimos el tamaño general del lienzo de 110 a 60
    const double size = 60;

    final Paint paint = Paint()..color = color;
    final Paint strokePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0; // Borde más delgado proporcional al nuevo tamaño

    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2.2, paint);
    canvas.drawCircle(
      const Offset(size / 2, size / 2),
      size / 2.2,
      strokePaint,
    );

    final TextPainter painter = TextPainter(textDirection: TextDirection.ltr);
    painter.text = TextSpan(
      text: numero.toString(),
      style: const TextStyle(
        fontSize: 26, // Reducimos el tamaño de la fuente de 45 a 26
        color: Colors.white,
        fontWeight: FontWeight.bold,
      ),
    );
    painter.layout();
    painter.paint(
      canvas,
      Offset((size - painter.width) / 2, (size - painter.height) / 2),
    );

    final img = await pictureRecorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    // ignore: deprecated_member_use
    return BitmapDescriptor.fromBytes(data!.buffer.asUint8List());
  }

  void _escucharRutaAsignada() {
    _rutaAsignadaSubscription?.cancel();
    final email = _driverEmail;
    _rutaAsignadaSubscription = escucharRutaAsignada(email).listen(
      (ruta) async {
        final notificacion = await cargarNotificacionRuta(email);

        if (!mounted) return;
        setState(() {
          _rutaAsignada = ruta;
          _notificacionRuta = notificacion;
          _cargando = false;
        });

        // Regenerar marcadores visuales si cambian los datos de fondo
        if (ruta != null && _polylines.isNotEmpty) {
          await _actualizarMarcadores(ruta['paradas']);
        }
      },
      onError: (_) {
        if (!mounted) return;
        setState(() => _cargando = false);
      },
    );
  }

  Future<void> _cargarRuta() async {
    setState(() {
      _cargando = true;
      _cargandoMapa = true;
    });
    final email = _driverEmail;
    final ruta = await cargarRutaAsignada(email);
    final notificacion = await cargarNotificacionRuta(email);

    if (!mounted) return;
    setState(() {
      _rutaAsignada = ruta;
      _notificacionRuta = notificacion;
      _cargando = false;
    });

    if (ruta != null) {
      await _generarMapaConductor(ruta);
    } else {
      setState(() => _cargandoMapa = false);
    }
  }

  Future<void> _generarMapaConductor(Map<String, dynamic> ruta) async {
    final origen = ruta['origen']?.toString() ?? '';
    final paradasRaw = ruta['paradas'] as List? ?? [];

    if (origen.isEmpty || paradasRaw.isEmpty) {
      setState(() => _cargandoMapa = false);
      return;
    }

    final paradas = paradasRaw
        .map((p) => (p as Map)['texto'].toString())
        .toList();
    final destino = paradas.last;
    final paradasIntermedias = paradas.length > 1
        ? paradas.sublist(0, paradas.length - 1)
        : <String>[];

    try {
      final rutas = await obtenerRutasGoogle(
        origen: origen,
        destino: destino,
        paradas: paradasIntermedias,
      );

      if (rutas.isNotEmpty) {
        final rutaOptima = rutas.first;
        _puntosParadasMapa = rutaOptima.puntosParadas;
        _puntoDestinoMapa = rutaOptima.puntos.last;

        final polyline = Polyline(
          polylineId: const PolylineId('ruta_conductor'),
          points: rutaOptima.puntos,
          color: Colors.blueAccent,
          width: 6,
        );

        if (!mounted) return;
        setState(() {
          _polylines = {polyline};
        });

        await _actualizarMarcadores(paradasRaw);

        if (!mounted) return;
        setState(() => _cargandoMapa = false);
        _ajustarCamara(rutaOptima.puntos);
      }
    } catch (e) {
      debugPrint('Error cargando mapa: $e');
      if (mounted) setState(() => _cargandoMapa = false);
    }
  }

  Future<void> _actualizarMarcadores(List<dynamic> paradasRaw) async {
    final nuevosMarkers = <Marker>{};
    final recorridoIniciado = paradasRaw.any((paradaRaw) {
      final estado = (paradaRaw as Map)['estado']?.toString() ?? 'Pendiente';
      return estado == 'En camino' || estado == 'Entregado';
    });

    if (_polylines.isNotEmpty) {
      nuevosMarkers.add(
        Marker(
          markerId: const MarkerId('origen'),
          position: _polylines.first.points.first,
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueGreen,
          ),
          infoWindow: const InfoWindow(title: 'Origen'),
        ),
      );
    }

    for (int i = 0; i < paradasRaw.length; i++) {
      final position = i < _puntosParadasMapa.length
          ? _puntosParadasMapa[i]
          : (_puntoDestinoMapa ?? const LatLng(0, 0));

      final estado = paradasRaw[i]['estado']?.toString() ?? 'Pendiente';

      Color colorMarcador;
      if (estado == 'Entregado') {
        colorMarcador = Colors.green;
      } else if (estado == 'En camino') {
        colorMarcador = Colors.orange;
      } else if (recorridoIniciado) {
        colorMarcador = const Color.fromARGB(255, 243, 33, 33);
      } else {
        colorMarcador = Colors.grey;
      }

      final icon = await _crearMarcadorNumerado(i + 1, colorMarcador);

      nuevosMarkers.add(
        Marker(
          markerId: MarkerId('parada_$i'),
          position: position,
          icon: icon,
          infoWindow: InfoWindow(
            title: 'Parada ${i + 1}',
            snippet: paradasRaw[i]['texto'],
          ),
        ),
      );
    }

    if (mounted) {
      setState(() {
        _markers = nuevosMarkers;
      });
    }
  }

  void _ajustarCamara(List<LatLng> puntos) {
    if (_mapController == null || puntos.isEmpty) return;

    double minLat = puntos.first.latitude;
    double maxLat = puntos.first.latitude;
    double minLng = puntos.first.longitude;
    double maxLng = puntos.first.longitude;

    for (final p in puntos) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        50,
      ),
    );
  }

  void _setMapGesturesEnabled(bool enabled) {
    if (_mapGesturesEnabled == enabled || !mounted) {
      return;
    }

    setState(() {
      _mapGesturesEnabled = enabled;
    });
  }

  Future<void> _abrirRutaDesdeNotificacion() async {
    final email = _driverEmail;
    await marcarNotificacionRutaLeida(email);
    final notificacionActualizada = await cargarNotificacionRuta(email);

    if (!mounted) return;
    setState(() {
      _notificacionRuta = notificacionActualizada;
    });

    await _cargarRuta();
  }

  Future<void> _guardarRutaActualizada(Map<String, dynamic> ruta) async {
    final email = _driverEmail;
    await guardarRutaAsignada(email, ruta);

    final paradas = ruta['paradas'] as List? ?? [];
    final rutaCompletada =
        ruta['estadoRecorrido'] == 'Completado' ||
        (paradas.isNotEmpty &&
            paradas.every((parada) {
              if (parada is! Map) {
                return false;
              }
              return parada['estado'] == 'Entregado';
            }));

    if (rutaCompletada) {
      await registrarRutaTerminada(ruta);
      await liberarRepartidorDeRutaActiva(email);
      return;
    }

    final globalAssignments = await cargarAsignacionesGlobales();
    final idx = globalAssignments.indexWhere(
      (a) => a['repartidorEmail'] == email,
    );
    if (idx != -1) {
      globalAssignments[idx] = ruta;
    } else {
      globalAssignments.add(ruta);
    }
    await guardarAsignacionesGlobales(globalAssignments);
  }

  Future<void> _iniciarRecorrido() async {
    if (_rutaAsignada == null) return;

    final paradas = List<Map<String, dynamic>>.from(
      (_rutaAsignada!['paradas'] as List).map(
        (p) => Map<String, dynamic>.from(p as Map),
      ),
    );

    if (paradas.isEmpty) return;

    for (final parada in paradas) {
      if (parada['estado'] != 'Entregado') {
        parada['estado'] = 'Pendiente';
      }
    }
    final primeraPendiente = paradas.indexWhere(
      (parada) => parada['estado'] != 'Entregado',
    );
    if (primeraPendiente == -1) {
      _rutaAsignada!['estadoRecorrido'] = 'Completado';
    } else {
      paradas[primeraPendiente]['estado'] = 'En camino';
      _rutaAsignada!['estadoRecorrido'] = 'En curso';
      _rutaAsignada!['fechaInicio'] ??= DateTime.now().toIso8601String();
    }

    _rutaAsignada!['paradas'] = paradas;
    await _guardarRutaActualizada(_rutaAsignada!);
    await _actualizarMarcadores(
      paradas,
    ); // Actualiza los colores en el mapa al instante

    if (!mounted) return;
    setState(() {});
  }

  Future<void> _marcarEntregado(int index) async {
    if (_rutaAsignada == null) return;

    final paradas = List<Map<String, dynamic>>.from(
      (_rutaAsignada!['paradas'] as List).map(
        (p) => Map<String, dynamic>.from(p as Map),
      ),
    );

    if (index < 0 || index >= paradas.length) return;

    final estadoAnterior = paradas[index]['estado']?.toString();
    final fechaEntrega = DateTime.now();

    paradas[index]['estado'] = 'Entregado';
    paradas[index]['fechaEntrega'] = fechaEntrega.toIso8601String();

    final siguiente = paradas.indexWhere(
      (parada) => parada['estado'] == 'Pendiente',
    );
    if (siguiente == -1) {
      _rutaAsignada!['estadoRecorrido'] = 'Completado';
      _rutaAsignada!['fechaCompletado'] = fechaEntrega.toIso8601String();
      _rutaAsignada!['estadoFinal'] = 'Completado';
    } else {
      paradas[siguiente]['estado'] = 'En camino';
      _rutaAsignada!['estadoRecorrido'] = 'En curso';
    }

    _rutaAsignada!['paradas'] = paradas;
    await _guardarRutaActualizada(_rutaAsignada!);
    if (estadoAnterior != 'Entregado') {
      try {
        await NotificacionesService().crearNotificacionEntrega(
          nombreRepartidor:
              _rutaAsignada!['repartidorNombre']?.toString() ?? '',
          emailRepartidor: _driverEmail,
          direccion: paradas[index]['texto']?.toString() ?? '',
          rutaId: (_rutaAsignada!['rutaId'] ?? _rutaAsignada!['id'])
              ?.toString(),
          fecha: fechaEntrega,
        );
      } catch (e) {
        debugPrint('No se pudo crear la notificacion interna: $e');
      }
    }
    await _actualizarMarcadores(
      paradas,
    ); // Actualiza los colores en el mapa al instante

    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      onDrawerChanged: (isOpened) {
        if (isOpened) {
          liberarFocoPlataforma();
        }
      },
      appBar: AppBar(
        title: const Text('Mi ruta asignada'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: _accionesPerfil(context),
      ),
      drawer: _buildMenuDrawer(context, currentRoute: '/mi-ruta'),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _rutaAsignada == null
          ? SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _buildEmptyState(),
                  ),
                ),
              ),
            )
          : _buildRutaConMapaCompleto(),
    );
  }

  Widget _buildRutaConMapaCompleto() {
    final colors = Theme.of(context).colorScheme;
    final mostrarNotificacion =
        _notificacionRuta != null && _notificacionRuta!['leida'] != true;

    return Stack(
      children: [
        Positioned.fill(child: _buildMapaConductor()),
        if (_cargandoMapa)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x33000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        Positioned(
          top: 12,
          right: 12,
          child: SafeArea(
            bottom: false,
            child: FloatingActionButton.small(
              heroTag: 'recargar_ruta_conductor',
              tooltip: 'Recargar ruta',
              onPressed: _cargarRuta,
              backgroundColor: Colors.white,
              foregroundColor: Colors.green[800],
              child: const Icon(Icons.refresh),
            ),
          ),
        ),
        Positioned(
          left: 12,
          bottom: 12,
          child: SafeArea(
            top: false,
            child: MouseRegion(
              onEnter: (_) => _setMapGesturesEnabled(false),
              onExit: (_) => _setMapGesturesEnabled(true),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => _setMapGesturesEnabled(false),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 320,
                    maxHeight: MediaQuery.sizeOf(context).height * 0.82,
                  ),
                  child: Material(
                    elevation: 10,
                    borderRadius: BorderRadius.circular(16),
                    color: colors.surface,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: _buildDetalleRuta(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (mostrarNotificacion)
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: _buildNotificacionRuta(),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMapaConductor() {
    if (_cargandoMapa) {
      return const ColoredBox(color: Color(0xFFE8F5E9));
    }

    return GoogleMap(
      onMapCreated: (controller) => _mapController = controller,
      initialCameraPosition: const CameraPosition(
        target: LatLng(-33.0458, -71.6197),
        zoom: 13,
      ),
      markers: _markers,
      polylines: _polylines,
      myLocationEnabled: true,
      myLocationButtonEnabled: true,
      scrollGesturesEnabled: _mapGesturesEnabled,
      zoomGesturesEnabled: _mapGesturesEnabled,
      rotateGesturesEnabled: _mapGesturesEnabled,
      tiltGesturesEnabled: _mapGesturesEnabled,
    );
  }

  Widget _buildEmptyState() {
    final colors = Theme.of(context).colorScheme;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.route_outlined, size: 96, color: Colors.grey),
        const SizedBox(height: 24),
        Text(
          'No tienes rutas asignadas',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          'Tu administrador de flota te asignará una ruta optimizada cuando esté disponible. Presiona Refrescar para comprobar.',
          style: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Center(
          child: OutlinedButton.icon(
            onPressed: _cargarRuta,
            icon: const Icon(Icons.refresh),
            label: const Text('Refrescar'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNotificacionRuta() {
    final colors = Theme.of(context).colorScheme;
    final titulo =
        _notificacionRuta!['titulo']?.toString() ?? 'Nueva ruta asignada';
    final mensaje =
        _notificacionRuta!['mensaje']?.toString() ??
        'Tienes una ruta pendiente.';
    final origen =
        _notificacionRuta!['origen']?.toString() ?? 'Origen no especificado';
    final paradas = _notificacionRuta!['paradas']?.toString() ?? '0';
    final distancia = _notificacionRuta!['distancia']?.toString() ?? 'N/A';
    final tiempo = _notificacionRuta!['tiempo']?.toString() ?? 'N/A';
    final criterio = _notificacionRuta!['criterio']?.toString() ?? 'N/A';

    return Card(
      elevation: 3,
      color: colors.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.primary),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.notifications_active,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        mensaje,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Divider(height: 20, color: colors.onPrimaryContainer),
            Text(
              'Origen: $origen',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onPrimaryContainer),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  'Paradas: $paradas',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                Text(
                  'Distancia: $distancia',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                Text(
                  'Tiempo: $tiempo',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                Text(
                  'Criterio: $criterio',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _abrirRutaDesdeNotificacion,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Entendido'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetalleRuta() {
    final colors = Theme.of(context).colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final origen = _rutaAsignada!['origen']?.toString() ?? 'No especificado';
    final paradas = _rutaAsignada!['paradas'] as List? ?? [];
    final distancia = _rutaAsignada!['distancia']?.toString() ?? 'N/A';
    final tiempo = _rutaAsignada!['tiempo']?.toString() ?? 'N/A';

    // Estadísticas
    final total = paradas.length;
    final entregados = paradas
        .where((p) => (p as Map)['estado'] == 'Entregado')
        .length;
    final porcentaje = total > 0 ? entregados / total : 0.0;
    final estadoRecorrido =
        _rutaAsignada!['estadoRecorrido']?.toString() ?? 'Pendiente';
    final completado = total > 0 && entregados == total;
    final recorridoIniciado =
        estadoRecorrido == 'En curso' ||
        paradas.any((p) => (p as Map)['estado'] == 'En camino') ||
        entregados > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          elevation: 3,
          color: isDark ? colors.surfaceContainerHighest : colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Resumen del viaje',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.trip_origin, size: 16, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Origen: $origen',
                        style: TextStyle(fontSize: 13, color: colors.onSurface),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text(
                      'Distancia: $distancia',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      'Tiempo estimado: $tiempo',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
                Divider(height: 24, color: colors.outlineVariant),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Progreso de entregas',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$entregados / $total completadas',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: porcentaje,
                    minHeight: 6,
                    color: completado ? Colors.green : Colors.orange,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 16),
                if (completado)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.primary),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          color: colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Recorrido completado',
                            style: TextStyle(
                              color: colors.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (!recorridoIniciado)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: total == 0 ? null : _iniciarRecorrido,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Iniciar recorrido'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.green[700],
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  )
                else
                  Row(
                    children: [
                      Icon(
                        Icons.local_shipping_outlined,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Recorrido en curso',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Paradas en ruta',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Actualizar lista',
              onPressed: _cargarRuta,
              color: colors.onSurface,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: SingleChildScrollView(
            primary: false,
            physics: const ClampingScrollPhysics(),
            child: Column(
              children: List.generate(total, (index) {
                final parada = paradas[index] as Map;
                final texto = parada['texto']?.toString() ?? '';
                final estado = parada['estado']?.toString() ?? 'Pendiente';
                final esParadaActual =
                    recorridoIniciado && estado == 'En camino';

                var estadoColor = colors.onSurfaceVariant;
                var estadoFondo = isDark
                    ? colors.surfaceContainerHigh
                    : colors.surfaceContainerHighest;
                if (estado == 'En camino') {
                  estadoColor = isDark
                      ? const Color(0xFF93C5FD)
                      : Colors.blue.shade700;
                  estadoFondo = isDark
                      ? const Color(0xFF1E3A8A)
                      : Colors.blue.withValues(alpha: 0.12);
                }
                if (estado == 'Entregado') {
                  estadoColor = isDark
                      ? const Color(0xFF86EFAC)
                      : Colors.green.shade700;
                  estadoFondo = isDark
                      ? const Color(0xFF14532D)
                      : Colors.green.withValues(alpha: 0.18);
                }

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: isDark
                      ? colors.surfaceContainerHighest
                      : colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: estadoFondo,
                      foregroundColor: estadoColor,
                      child: Text('${index + 1}'),
                    ),
                    title: Text(
                      texto,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Chip(
                            label: Text(estado),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: estadoFondo,
                            side: BorderSide(color: estadoColor),
                            labelStyle: TextStyle(
                              color: estadoColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (esParadaActual)
                            FilledButton.icon(
                              onPressed: () => _marcarEntregado(index),
                              icon: const Icon(Icons.check),
                              label: const Text('Entregado'),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.green[700],
                                foregroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ],
    );
  }
}

// Pantalla reutilizable para modulos que aun no tienen funcionalidad.
class PantallaModuloEnDesarrollo extends StatelessWidget {
  const PantallaModuloEnDesarrollo({super.key, required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: _accionesAdmin(context),
      ),
      drawer: _buildMenuDrawer(context, currentRoute: '/inventario'),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Módulo en desarrollo',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

// ==========================================
// PANTALLA PERFIL
// ==========================================
class PantallaPerfilLegacy extends StatelessWidget {
  const PantallaPerfilLegacy({super.key});

  Future<void> _cerrarSesion(BuildContext context) async {
    await confirmarYCerrarSesion(context, mensaje: 'Quieres cerrar tu sesion?');
  }

  @override
  Widget build(BuildContext context) {
    final user = AppAuth.instance.currentUser;

    // Supabase Auth entrega nombre y correo si existen; los otros datos quedan
    // preparados como placeholders hasta conectar una base de datos de perfil.
    final nombre = user?.displayName?.trim().isNotEmpty == true
        ? user!.displayName!
        : 'Nombre no registrado';
    final email = user?.email ?? 'Email no registrado';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.account_circle,
                    size: 96,
                    color: Colors.green[700],
                  ),
                  const SizedBox(height: 24),
                  _DatoPerfil(
                    icono: Icons.person_outline,
                    etiqueta: 'Nombre',
                    valor: nombre,
                  ),
                  _DatoPerfil(
                    icono: Icons.email_outlined,
                    etiqueta: 'Correo',
                    valor: email,
                  ),
                  const _DatoPerfil(
                    icono: Icons.phone_outlined,
                    etiqueta: 'Telefono',
                    valor: 'No registrado',
                  ),
                  const _DatoPerfil(
                    icono: Icons.public,
                    etiqueta: 'Region',
                    valor: 'No registrada',
                  ),
                  const _DatoPerfil(
                    icono: Icons.map_outlined,
                    etiqueta: 'Comuna',
                    valor: 'No registrada',
                  ),
                  const _DatoPerfil(
                    icono: Icons.home_outlined,
                    etiqueta: 'Direccion',
                    valor: 'No registrada',
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => _cerrarSesion(context),
                    icon: const Icon(Icons.logout),
                    label: const Text('Cerrar sesión'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: Colors.green[700],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Fila visual reutilizable para los datos del perfil.
class _DatoPerfil extends StatelessWidget {
  const _DatoPerfil({
    required this.icono,
    required this.etiqueta,
    required this.valor,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(icono, color: Colors.green),
        title: Text(etiqueta),
        subtitle: Text(valor),
      ),
    );
  }
}

// ==========================================
// PANTALLA DASHBOARD (Mantenida del equipo)
// ==========================================
class PantallaDashboard extends StatelessWidget {
  const PantallaDashboard({super.key});

  Future<void> _cerrarSesion(BuildContext context) async {
    await confirmarYCerrarSesion(
      context,
      mensaje: 'Esta seguro del cierre de sesion?',
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AppAuth.instance.currentUser;
    final email = user?.email ?? 'usuario';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ruteando - Dashboard'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: [
          TextButton.icon(
            onPressed: () => _cerrarSesion(context),
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text(
              'Cerrar sesión',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Acceso autorizado',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Sesión activa para: $email',
                      style: const TextStyle(fontSize: 16),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Gestión de sesión ahora controlada por Supabase Auth.',
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (context) => const PantallaRuta(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.route),
                      label: const Text('Generar ruta'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: Colors.green[700],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PantallaCambioContrasenaObligatorio extends StatefulWidget {
  const PantallaCambioContrasenaObligatorio({super.key});

  @override
  State<PantallaCambioContrasenaObligatorio> createState() =>
      _PantallaCambioContrasenaObligatorioState();
}

class _PantallaCambioContrasenaObligatorioState
    extends State<PantallaCambioContrasenaObligatorio> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _cambiarContrasena() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final user = AppAuth.instance.currentUser;
      if (user == null) {
        throw AppAuthException(
          code: 'no-current-user',
          message: 'No hay una sesion activa.',
        );
      }

      await user.updatePassword(_passwordController.text.trim());
      await marcarContrasenaCambiada(user: user);

      if (!mounted) {
        return;
      }

      Navigator.of(context).pushReplacementNamed('/mis-pedidos');
    } on AppAuthException catch (e) {
      setState(() {
        _isSaving = false;
        _errorMessage = _mensajeErrorCambioContrasena(e.message);
      });
    } catch (e) {
      setState(() {
        _isSaving = false;
        _errorMessage = _mensajeErrorCambioContrasena(e.toString());
      });
    }
  }

  String _mensajeErrorCambioContrasena(String? mensaje) {
    final texto = mensaje?.toLowerCase() ?? '';
    if (texto.contains('password') ||
        texto.contains('contrasena') ||
        texto.contains('contraseña') ||
        texto.contains('422')) {
      return 'La nueva contraseña no cumple la política de seguridad. Usa mínimo 8 caracteres, una mayúscula, una minúscula y un número.';
    }

    return 'No se pudo cambiar la contraseña. ${mensaje ?? ''}'.trim();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final errorColor = colors.brightness == Brightness.dark
        ? const Color(0xFFFFB4AB)
        : const Color(0xFFB91C1C);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cambiar contraseña'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_reset, size: 72, color: Colors.green),
                  const SizedBox(height: 24),
                  const Text(
                    'Debes cambiar tu contraseña antes de continuar.',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _passwordController,
                    decoration: InputDecoration(
                      labelText: 'Nueva contraseña',
                      prefixIcon: const Icon(Icons.lock),
                      errorStyle: TextStyle(
                        color: errorColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    obscureText: true,
                    validator: (v) => (v == null || v.trim().length < 8)
                        ? 'Mínimo 8 caracteres'
                        : (!_contrasenaSegura(v.trim())
                              ? 'Usa mayúscula, minúscula y número'
                              : null),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _confirmPasswordController,
                    decoration: InputDecoration(
                      labelText: 'Confirmar contraseña',
                      prefixIcon: const Icon(Icons.lock_outline),
                      errorStyle: TextStyle(
                        color: errorColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    obscureText: true,
                    validator: (v) => (v != _passwordController.text)
                        ? 'Las contraseñas no coinciden'
                        : null,
                  ),
                  const SizedBox(height: 20),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: errorColor,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  FilledButton(
                    onPressed: _isSaving ? null : _cambiarContrasena,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: Colors.green[700],
                    ),
                    child: _isSaving
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text(
                            'Guardar nueva contraseña',
                            style: TextStyle(fontSize: 16),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _contrasenaSegura(String valor) {
    return valor.length >= 8 &&
        RegExp(r'[A-Z]').hasMatch(valor) &&
        RegExp(r'[a-z]').hasMatch(valor) &&
        RegExp(r'[0-9]').hasMatch(valor);
  }
}

// ==========================================
// PANTALLA LOGIN (conectada a Supabase Auth)
// ==========================================
class PantallaLogin extends StatefulWidget {
  const PantallaLogin({super.key});
  @override
  State<PantallaLogin> createState() => _PantallaLoginState();
}

class _PantallaLoginState extends State<PantallaLogin> {
  final _formKey = GlobalKey<FormState>();
  String _email = '';
  String _password = '';
  bool _isLoading = false;
  bool _mostrarPassword = false;
  String? _errorMessage;

  PageRouteBuilder<void> _buildSlideRoute(Widget page) {
    return PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final offsetAnimation = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation);

        return SlideTransition(position: offsetAnimation, child: child);
      },
    );
  }

  Future<void> _iniciarSesion() async {
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Conexion real con Supabase Auth
      final credential = await AppAuth.instance.signInWithEmailAndPassword(
        email: _email,
        password: _password,
      );
      final user = credential.user ?? AppAuth.instance.currentUser;
      if (user == null) {
        throw StateError('No se pudo obtener la sesion del usuario.');
      }

      final estado = await _cargarEstadoSesion(user);
      if (estado.cuentaDeshabilitada) {
        await limpiarEstadoSesionActual();
        await AppAuth.instance.signOut();
        if (!mounted) {
          return;
        }

        setState(() {
          _isLoading = false;
          _errorMessage =
              'Esta cuenta ya no esta vinculada a la empresa. Contacta al administrador.';
        });
        return;
      }
      // No necesitamos hacer Navigator.push, el StreamBuilder de main() detectará el cambio y mostrará el Dashboard.
      if (mounted) {
        setState(() => _isLoading = false);
      }
      if (!mounted) {
        return;
      }

      if (estado.rol == RolUsuario.repartidor) {
        if (estado.debeCambiarContrasena) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute<void>(
              builder: (_) => const PantallaCambioContrasenaObligatorio(),
            ),
            (route) => false,
          );
        } else {
          Navigator.of(
            context,
          ).pushNamedAndRemoveUntil('/mis-pedidos', (route) => false);
        }
        return;
      }

      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil('/inicio', (route) => false);
    } on AppAuthException catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Error: ${e.message}';
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'No se pudo iniciar sesion: $e';
      });
    }
  }

  void _abrirRegistro() {
    Navigator.of(context).push(_buildSlideRoute(const PantallaRegistro()));
  }

  void _abrirCrearContrasena() {
    Navigator.of(
      context,
    ).push(_buildSlideRoute(const PantallaCrearContrasena()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ruteando - Acceso Seguro'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.local_shipping,
                    size: 80,
                    color: Colors.green,
                  ),
                  const SizedBox(height: 32),
                  TextFormField(
                    decoration: InputDecoration(
                      labelText: 'Correo electrónico',
                      prefixIcon: Icon(Icons.email),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) => (v == null || !v.contains('@'))
                        ? 'Correo inválido'
                        : null,
                    onSaved: (v) => _email = v!.trim(),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    decoration: InputDecoration(
                      labelText: 'Contraseña',
                      prefixIcon: const Icon(Icons.lock),
                      suffixIcon: IconButton(
                        tooltip: _mostrarPassword
                            ? 'Ocultar contraseña'
                            : 'Mostrar contraseña',
                        onPressed: () {
                          setState(() {
                            _mostrarPassword = !_mostrarPassword;
                          });
                        },
                        icon: Icon(
                          _mostrarPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                    obscureText: !_mostrarPassword,
                    validator: (v) => (v == null || v.length < 6)
                        ? 'Mínimo 6 caracteres'
                        : null,
                    onSaved: (v) => _password = v!,
                  ),
                  const SizedBox(height: 24),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  FilledButton(
                    onPressed: _isLoading ? null : _iniciarSesion,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: Colors.green[700],
                    ),
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text(
                            'Iniciar Sesión',
                            style: TextStyle(fontSize: 16),
                          ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _abrirRegistro,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text(
                      'Registrarme',
                      style: TextStyle(fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _abrirCrearContrasena,
                    child: const Text(
                      '¿Olvidaste tu contraseña? Crear nueva contraseña',
                      style: TextStyle(color: Colors.green, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// PANTALLA CREAR CONTRASEÑA (Recuperación via enlace por correo)
// ==========================================
class PantallaCuentaDeshabilitada extends StatelessWidget {
  const PantallaCuentaDeshabilitada({super.key});

  Future<void> _cerrarSesion() async {
    await limpiarEstadoSesionActual();
    await AppAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.block, size: 72, color: Colors.red),
                const SizedBox(height: 20),
                const Text(
                  'Cuenta no disponible',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Esta cuenta ya no esta vinculada a la empresa.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _cerrarSesion,
                  icon: const Icon(Icons.logout),
                  label: const Text('Volver al inicio de sesion'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PantallaCrearContrasena extends StatefulWidget {
  const PantallaCrearContrasena({super.key});
  @override
  State<PantallaCrearContrasena> createState() =>
      _PantallaCrearContrasenaState();
}

class _PantallaCrearContrasenaState extends State<PantallaCrearContrasena> {
  final _formKey = GlobalKey<FormState>();
  String _email = '';
  bool _isLoading = false;
  bool _enviado = false;
  String? _errorMessage;

  Future<void> _enviarEnlace() async {
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await AppAuth.instance.sendPasswordResetEmail(email: _email);
      setState(() {
        _enviado = true;
        _isLoading = false;
      });
    } on AppAuthException catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Error: ${e.message}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear nueva contraseña'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _enviado ? _vistaMensajeExito() : _vistaFormulario(),
          ),
        ),
      ),
    );
  }

  Widget _vistaFormulario() {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.lock_reset, size: 80, color: Colors.green),
          const SizedBox(height: 24),
          const Text(
            'Crear contraseña',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Ingresa tu correo electrónico y te enviaremos un enlace para crear o restablecer tu contraseña.',
            style: TextStyle(fontSize: 14, color: Colors.grey),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 28),
          TextFormField(
            decoration: const InputDecoration(
              labelText: 'Correo electrónico',
              prefixIcon: Icon(Icons.email),
            ),
            keyboardType: TextInputType.emailAddress,
            validator: (v) => (v == null || !v.contains('@'))
                ? 'Ingresa un correo válido'
                : null,
            onSaved: (v) => _email = v!.trim(),
          ),
          const SizedBox(height: 24),
          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                _errorMessage!,
                style: const TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          FilledButton.icon(
            onPressed: _isLoading ? null : _enviarEnlace,
            icon: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.send),
            label: const Text('Enviar enlace', style: TextStyle(fontSize: 16)),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Colors.green[700],
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Volver al inicio de sesión'),
          ),
        ],
      ),
    );
  }

  Widget _vistaMensajeExito() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.mark_email_read_outlined,
          size: 90,
          color: Colors.green,
        ),
        const SizedBox(height: 24),
        const Text(
          '¡Enlace enviado!',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          'Hemos enviado un enlace a $_email.\nRevisa tu bandeja de entrada y sigue las instrucciones para crear tu nueva contraseña.',
          style: const TextStyle(fontSize: 15, color: Colors.black87),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
          label: const Text(
            'Volver al inicio de sesión',
            style: TextStyle(fontSize: 16),
          ),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            backgroundColor: Colors.green[700],
          ),
        ),
      ],
    );
  }
}

// ==========================================
// PANTALLA REGISTRO (conectada a Supabase Auth)
// ==========================================
class PantallaRegistro extends StatefulWidget {
  const PantallaRegistro({super.key});
  @override
  State<PantallaRegistro> createState() => _PantallaRegistroState();
}

class _PantallaRegistroState extends State<PantallaRegistro> {
  final _personalFormKey = GlobalKey<FormState>();
  final _addressFormKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _regionController = TextEditingController();
  final _comunaController = TextEditingController();
  final _ciudadController = TextEditingController();
  final _calleController = TextEditingController();
  final _numeroController = TextEditingController();
  final _detallesController = TextEditingController();
  bool _isSaving = false;
  bool _showAddressStep = false;

  void _goToAddressStep() {
    if (!_personalFormKey.currentState!.validate()) return;
    setState(() => _showAddressStep = true);
  }

  void _goToPersonalStep() {
    setState(() => _showAddressStep = false);
  }

  Future<void> registerUser() async {
    if (!_addressFormKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final direccion = [
        _calleController.text.trim(),
        _numeroController.text.trim(),
        _detallesController.text.trim(),
      ].where((valor) => valor.isNotEmpty).join(' ');

      await supabaseAuth.registerPublicUser(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
        name: _nameController.text.trim(),
        region: _regionController.text.trim(),
        comuna: _comunaController.text.trim(),
        direccion: direccion,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Usuario ${_nameController.text} registrado como repartidor.",
          ),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context);
    } on AppAuthException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Error: ${e.message}"),
          backgroundColor: Colors.red,
        ),
      );
    } on SupabaseAuthException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Error: ${e.message}"),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro de usuario'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        leading: _showAddressStep
            ? IconButton(
                onPressed: _goToPersonalStep,
                icon: const Icon(Icons.arrow_back),
              )
            : null,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (child, animation) {
                final offsetAnimation = Tween<Offset>(
                  begin: const Offset(0.08, 0),
                  end: Offset.zero,
                ).animate(animation);

                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: offsetAnimation,
                    child: child,
                  ),
                );
              },
              child: _showAddressStep
                  ? _buildAddressStep()
                  : _buildPersonalInfoStep(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPersonalInfoStep() {
    return Form(
      key: _personalFormKey,
      child: Column(
        key: const ValueKey('personal-step'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.person_add_alt_1, size: 56, color: Colors.green),
          const SizedBox(height: 16),
          const Text(
            'Información personal',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Nombre completo',
              prefixIcon: Icon(Icons.person),
            ),
            validator: (v) => (v == null || v.isEmpty) ? 'Requerido' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _emailController,
            decoration: const InputDecoration(
              labelText: 'Correo electrónico',
              prefixIcon: Icon(Icons.email),
            ),
            keyboardType: TextInputType.emailAddress,
            validator: (v) =>
                (v == null || !v.contains('@')) ? 'Correo inválido' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _passwordController,
            decoration: const InputDecoration(
              labelText: 'Contraseña',
              prefixIcon: Icon(Icons.lock),
            ),
            obscureText: true,
            validator: (v) {
              final valor = v?.trim() ?? '';
              if (valor.length < 8) {
                return 'Mínimo 8 caracteres';
              }
              if (!RegExp(r'[A-Z]').hasMatch(valor) ||
                  !RegExp(r'[a-z]').hasMatch(valor) ||
                  !RegExp(r'[0-9]').hasMatch(valor)) {
                return 'Usa mayúscula, minúscula y número';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmPasswordController,
            decoration: const InputDecoration(
              labelText: 'Confirmar contraseña',
              prefixIcon: Icon(Icons.lock_outline),
            ),
            obscureText: true,
            validator: (v) => (v != _passwordController.text)
                ? 'Las contraseñas no coinciden'
                : null,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _goToAddressStep,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Colors.green[700],
            ),
            child: const Text('Siguiente', style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
    );
  }

  Widget _buildAddressStep() {
    return Form(
      key: _addressFormKey,
      child: Column(
        key: const ValueKey('address-step'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.home_work_outlined, size: 72, color: Colors.green),
          const SizedBox(height: 24),
          const Text(
            'Dirección',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _regionController,
            decoration: const InputDecoration(
              labelText: 'Región',
              prefixIcon: Icon(Icons.public),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _comunaController,
            decoration: const InputDecoration(
              labelText: 'Comuna',
              prefixIcon: Icon(Icons.map),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ciudadController,
            decoration: const InputDecoration(
              labelText: 'Ciudad',
              prefixIcon: Icon(Icons.location_city),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _calleController,
            decoration: const InputDecoration(
              labelText: 'Calle',
              prefixIcon: Icon(Icons.signpost),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _numeroController,
            decoration: const InputDecoration(
              labelText: 'Número',
              prefixIcon: Icon(Icons.pin),
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _detallesController,
            decoration: const InputDecoration(
              labelText: 'Detalles',
              prefixIcon: Icon(Icons.notes),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _isSaving ? null : registerUser,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Colors.green[700],
            ),
            child: _isSaving
                ? const CircularProgressIndicator(color: Colors.white)
                : const Text('Registrarse', style: TextStyle(fontSize: 16)),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _isSaving ? null : _goToPersonalStep,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('Volver', style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
    );
  }
}
