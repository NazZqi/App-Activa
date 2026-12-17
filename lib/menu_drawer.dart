import 'package:flutter/material.dart';

import 'roles.dart';
import 'web_focus_helper.dart'
    if (dart.library.html) 'web_focus_helper_web.dart';
import 'colores.dart';

class AppMenuDrawer extends StatelessWidget {
  const AppMenuDrawer({super.key, this.currentRoute});

  final String? currentRoute;

  Future<void> _abrirRuta(BuildContext context, String routeName) async {
    liberarFocoPlataforma();
    final navigator = Navigator.of(context);
    navigator.pop();

    if (routeName == currentRoute) {
      return;
    }

    final rol = await cargarRolUsuario();
    final esRutaAdmin =
        routeName != '/mis-pedidos' &&
        routeName != '/mi-ruta' &&
        routeName != '/estado-entregas';
    if (esRutaAdmin && !puedeAdministrar(rol)) {
      navigator.pushReplacementNamed('/mis-pedidos');
      return;
    }

    navigator.pushReplacementNamed(routeName);
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: FutureBuilder<RolUsuario>(
          future: cargarRolUsuario(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final rol = snapshot.data ?? RolUsuario.admin;
            final esAdmin = puedeAdministrar(rol);

            return ListView(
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
                if (esAdmin) ...[
                  _DrawerRouteTile(
                    icon: Icons.home_outlined,
                    title: 'Inicio',
                    selected: currentRoute == '/inicio',
                    onTap: () => _abrirRuta(context, '/inicio'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Pedidos',
                    selected: currentRoute == '/pedidos',
                    onTap: () => _abrirRuta(context, '/pedidos'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.groups_outlined,
                    title: 'Clientes',
                    selected: currentRoute == '/clientes',
                    onTap: () => _abrirRuta(context, '/clientes'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.alt_route,
                    title: 'Rutas',
                    selected: currentRoute == '/rutas',
                    onTap: () => _abrirRuta(context, '/rutas'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.location_searching,
                    title: '¿Dónde está el repartidor?',
                    selected: currentRoute == '/ubicaciones',
                    onTap: () => _abrirRuta(context, '/ubicaciones'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.assignment_outlined,
                    title: 'Asignación de pedidos',
                    selected: currentRoute == '/asignacion-rutas',
                    onTap: () => _abrirRuta(context, '/asignacion-rutas'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.monitor_heart_outlined,
                    title: 'Monitoreo de Entregas',
                    selected: currentRoute == '/monitoreo-entregas',
                    onTap: () => _abrirRuta(context, '/monitoreo-entregas'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.people_alt_outlined,
                    title: 'Repartidores',
                    selected: currentRoute == '/repartidores',
                    onTap: () => _abrirRuta(context, '/repartidores'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.inventory_2_outlined,
                    title: 'Inventario',
                    selected: currentRoute == '/inventario',
                    onTap: () => _abrirRuta(context, '/inventario'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.business_outlined,
                    title: 'Empresas',
                    selected: currentRoute == '/empresa',
                    onTap: () => _abrirRuta(context, '/empresa'),
                  ),
                ] else ...[
                  _DrawerRouteTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Mis pedidos',
                    selected: currentRoute == '/mis-pedidos',
                    onTap: () => _abrirRuta(context, '/mis-pedidos'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.route_outlined,
                    title: 'Mi ruta asignada',
                    selected: currentRoute == '/mi-ruta',
                    onTap: () => _abrirRuta(context, '/mi-ruta'),
                  ),
                  _DrawerRouteTile(
                    icon: Icons.fact_check_outlined,
                    title: 'Estado de entregas',
                    selected: currentRoute == '/estado-entregas',
                    onTap: () => _abrirRuta(context, '/estado-entregas'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DrawerRouteTile extends StatelessWidget {
  const _DrawerRouteTile({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fondoSeleccionado = colors.brightness == Brightness.dark
        ? colors.surfaceContainerHighest
        : Colors.white;

    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      selected: selected,
      selectedTileColor: fondoSeleccionado,
      selectedColor: colors.onSurface,
      iconColor: selected ? colors.onSurface : colors.onSurfaceVariant,
      textColor: selected ? colors.onSurface : colors.onSurface,
      onTap: onTap,
    );
  }
}
