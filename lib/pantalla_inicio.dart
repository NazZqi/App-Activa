part of 'main.dart';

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
    _resumenFuture = _DashboardResumen.cargar();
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
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
        actions: _accionesAdmin(context),
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              DrawerHeader(
                margin: EdgeInsets.zero,
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: azulActivaClaro,
                      child: Icon(
                        Icons.local_shipping,
                        color: azulActiva,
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
                leading: const Icon(Icons.groups_outlined),
                title: const Text('Clientes'),
                onTap: () {
                  Navigator.pop(context);
                  _abrirRutaInicio(context, '/clientes');
                },
              ),
              ListTile(
                leading: const Icon(Icons.alt_route),
                title: const Text('Rutas'),
                onTap: () => _abrirRutas(context),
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
                Icon(Icons.local_shipping, size: 90, color: azulActivaMedio),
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
                    color: Color(0xFF3F454A),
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
  });

  final int rutasActivas;
  final int entregasEnCurso;
  final int repartidoresActivos;
  final int productosEnInventario;

  static Future<_DashboardResumen> cargar() async {
    var rutasActivas = 0;
    var entregasEnCurso = 0;
    var repartidoresActivos = 0;
    var productosEnInventario = 0;

    try {
      final pendientes = (await SupabasePedidosRepository().listar())
          .where((pedido) => !pedido.completado)
          .toList();
      // Repartidores con algo por entregar y pedidos sin cerrar.
      rutasActivas = {
        for (final pedido in pendientes) pedido.vendedorEmail,
      }.length;
      entregasEnCurso = pendientes.length;
    } catch (error) {
      debugPrint('No se pudo cargar resumen de pedidos: $error');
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

    return _DashboardResumen(
      rutasActivas: rutasActivas,
      entregasEnCurso: entregasEnCurso,
      repartidoresActivos: repartidoresActivos,
      productosEnInventario: productosEnInventario,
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
          colors: [Color(0xFF234F6E), Color(0xFF2E648B)],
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
          colors: [Color(0xFF12171A), Color(0xFF0B0E10)],
        ),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compacto = constraints.maxHeight < 620 || width < 255;
            final avatarRadius = compacto ? 28.0 : 34.0;
            final itemHeight = compacto ? 43.0 : 48.0;

            return SingleChildScrollView(
              child: Column(
                children: [
                  CircleAvatar(
                    radius: avatarRadius,
                    backgroundColor: const Color(0xFFDDE9F2),
                    child: Icon(
                      Icons.local_shipping,
                      color: azulActiva,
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
                      color: const Color(0xFF8EB4D0),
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
                    icon: Icons.groups_outlined,
                    title: 'Clientes',
                    height: itemHeight,
                    compacto: compacto,
                    onTap: () => onAbrirRuta('/clientes'),
                  ),
                  _InicioSidebarItem(
                    icon: Icons.alt_route,
                    title: 'Rutas',
                    height: itemHeight,
                    compacto: compacto,
                    onTap: () => onAbrirRuta('/rutas'),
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
                  const SizedBox(height: 8),
                  const Divider(color: Color(0x35FFFFFF), height: 1),
                ],
              ),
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
        color: selected ? const Color(0xFF234F6E) : Colors.transparent,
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
                      color: azulActivaMedio,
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
                        color: const Color(0xFF3F454A),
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
      color: const Color(0xFFF7F8F9),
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
              );

          final tarjetas = [
            _ResumenDashboardCard(
              icon: Icons.route_outlined,
              titulo: 'Repartidores en ruta',
              valor: resumen.rutasActivas,
              accion: 'Ver en el mapa',
              onTap: () => onAbrirRuta('/pedidos'),
            ),
            _ResumenDashboardCard(
              icon: Icons.local_shipping,
              titulo: 'Pedidos pendientes',
              valor: resumen.entregasEnCurso,
              accion: 'Ver pedidos',
              onTap: () => onAbrirRuta('/pedidos'),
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
                        backgroundColor: const Color(0xFFDDE9F2),
                        child: Icon(icon, color: azulActiva, size: iconSize),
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
                            color: azulActiva,
                            fontSize: compacto ? 10 : 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right, color: azulActiva, size: 19),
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
