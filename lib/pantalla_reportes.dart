import 'package:flutter/material.dart';

import 'colores.dart';
import 'descarga_archivo.dart' if (dart.library.js) 'descarga_archivo_web.dart';
import 'models/pedido.dart';
import 'models/reporte.dart';
import 'services/pedidos_service.dart';
import 'services/supabase_rest_service.dart';

/// Un cambio registrado en la base (tabla auditoria).
class EventoAuditoria {
  const EventoAuditoria({
    required this.tabla,
    required this.registroId,
    required this.accion,
    required this.usuario,
    required this.fecha,
    this.antes,
    this.despues,
  });

  final String tabla;
  final String registroId;
  final String accion;
  final String usuario;
  final DateTime fecha;
  final Map<String, dynamic>? antes;
  final Map<String, dynamic>? despues;

  factory EventoAuditoria.desdeFila(Map<String, dynamic> fila) =>
      EventoAuditoria(
        tabla: fila['tabla']?.toString() ?? '',
        registroId: fila['registro_id']?.toString() ?? '',
        accion: fila['accion']?.toString() ?? '',
        usuario: fila['usuario']?.toString() ?? '',
        fecha:
            DateTime.tryParse(fila['fecha']?.toString() ?? '')?.toLocal() ??
            DateTime.now(),
        antes: fila['antes'] is Map
            ? Map<String, dynamic>.from(fila['antes'] as Map)
            : null,
        despues: fila['despues'] is Map
            ? Map<String, dynamic>.from(fila['despues'] as Map)
            : null,
      );

  /// Columnas que cambiaron en una edicion.
  List<String> get cambios {
    final a = antes;
    final d = despues;
    if (a == null || d == null) return const [];
    return [
      for (final clave in d.keys)
        if (clave != 'actualizado' && '${a[clave]}' != '${d[clave]}') clave,
    ];
  }
}

Future<List<EventoAuditoria>> cargarAuditoria({int limite = 100}) async {
  final filas = await supabaseRest.select(
    'auditoria',
    order: 'fecha.desc',
    limit: limite,
    estricto: true,
  );
  return filas.map(EventoAuditoria.desdeFila).toList();
}

enum _Periodo { hoy, semana, mes, otro }

/// Ventas del periodo (por vendedor, producto, pago y dia) y la actividad
/// reciente en la base.
class PantallaReportes extends StatefulWidget {
  const PantallaReportes({
    super.key,
    required this.repositorio,
    required this.cargarVendedores,
    this.auditoria = cargarAuditoria,
    this.drawer,
    this.actions,
    this.ahora,
    this.descargar,
  });

  final PedidosRepository repositorio;
  final Future<List<Map<String, String>>> Function() cargarVendedores;
  final Future<List<EventoAuditoria>> Function() auditoria;
  final Widget? drawer;
  final List<Widget>? actions;
  final DateTime Function()? ahora;
  final Future<bool> Function(String nombre, String contenido)? descargar;

  @override
  State<PantallaReportes> createState() => _PantallaReportesState();
}

class _PantallaReportesState extends State<PantallaReportes>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() {
      if (_tabs.index == 1 && _eventos == null && _errorEventos == null) {
        _cargarEventos();
      }
    });

  List<Pedido> _pedidos = [];
  Map<String, String> _nombres = {};
  List<EventoAuditoria>? _eventos;
  String? _errorEventos;
  bool _cargando = true;
  String? _error;
  _Periodo _periodo = _Periodo.semana;
  late DateTimeRange _rango = _rangoDe(_Periodo.semana);

  DateTime get _hoy {
    final ahora = (widget.ahora ?? DateTime.now)();
    return DateTime(ahora.year, ahora.month, ahora.day);
  }

  DateTimeRange _rangoDe(_Periodo periodo) => switch (periodo) {
    _Periodo.hoy => DateTimeRange(start: _hoy, end: _hoy),
    _Periodo.semana => DateTimeRange(
      start: _hoy.subtract(const Duration(days: 6)),
      end: _hoy,
    ),
    _Periodo.mes => DateTimeRange(
      start: DateTime(_hoy.year, _hoy.month),
      end: _hoy,
    ),
    _Periodo.otro => _rango,
  };

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final pedidos = await widget.repositorio.listar();
      var nombres = _nombres;
      try {
        nombres = {
          for (final v in await widget.cargarVendedores())
            (v['correo'] ?? '').toLowerCase().trim(): v['nombre'] ?? '',
        };
      } catch (e) {
        debugPrint('No se pudieron cargar los vendedores: $e');
      }
      if (!mounted) return;
      setState(() {
        _pedidos = pedidos;
        _nombres = nombres;
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('No se pudieron cargar las ventas: $e');
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar las ventas.';
      });
    }
  }

  Future<void> _cargarEventos() async {
    try {
      final eventos = await widget.auditoria();
      if (mounted) setState(() => _eventos = eventos);
    } catch (e) {
      debugPrint('No se pudo cargar la actividad: $e');
      if (mounted) {
        setState(() {
          _errorEventos =
              'No se pudo cargar la actividad. Revisa que el esquema '
              'de la base este actualizado.';
        });
      }
    }
  }

  String _nombre(String correo) {
    final nombre = _nombres[correo.toLowerCase().trim()] ?? '';
    return nombre.isEmpty ? correo : nombre;
  }

  Future<void> _elegirPeriodo(_Periodo periodo) async {
    if (periodo == _Periodo.otro) {
      final rango = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: _hoy,
        initialDateRange: _rango,
      );
      if (rango == null) return;
      setState(() {
        _periodo = periodo;
        _rango = rango;
      });
      return;
    }
    setState(() {
      _periodo = periodo;
      _rango = _rangoDe(periodo);
    });
  }

  Future<void> _exportar(ReporteVentas reporte) async {
    String iso(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    final nombre = 'ventas_${iso(reporte.desde)}_a_${iso(reporte.hasta)}.csv';
    bool guardado;
    try {
      guardado = await (widget.descargar ?? descargarArchivo)(
        nombre,
        csvVentas(reporte, _nombre),
      );
    } catch (e) {
      debugPrint('No se pudo descargar: $e');
      guardado = false;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          guardado
              ? 'Se descargó $nombre.'
              : 'La descarga solo funciona desde el navegador.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reporte = reporteVentas(_pedidos, _rango.start, _rango.end);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes'),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Exportar ventas',
            onPressed: reporte.ventas.isEmpty ? null : () => _exportar(reporte),
            icon: const Icon(Icons.download),
          ),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargar,
            icon: const Icon(Icons.refresh),
          ),
          ...?widget.actions,
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(text: 'Ventas'),
            Tab(text: 'Actividad'),
          ],
        ),
      ),
      drawer: widget.drawer,
      body: Material(
        color: Theme.of(context).colorScheme.surface,
        child: TabBarView(
          controller: _tabs,
          children: [
            _cargando
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _ventas(reporte),
            _actividad(),
          ],
        ),
      ),
    );
  }

  Widget _ventas(ReporteVentas reporte) {
    final texto = Theme.of(context).textTheme;
    final vendedores = reporte.porVendedor.entries.toList()
      ..sort((a, b) => b.value.monto.compareTo(a.value.monto));
    final productos = reporte.porProducto.entries.toList()
      ..sort((a, b) => b.value.unidades.compareTo(a.value.unidades));
    final pagos = reporte.porFormaPago.entries.toList()
      ..sort((a, b) => b.value.monto.compareTo(a.value.monto));

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (periodo, etiqueta) in [
                  (_Periodo.hoy, 'Hoy'),
                  (_Periodo.semana, 'Últimos 7 días'),
                  (_Periodo.mes, 'Este mes'),
                  (_Periodo.otro, 'Elegir fechas'),
                ])
                  ChoiceChip(
                    label: Text(etiqueta),
                    selected: _periodo == periodo,
                    onSelected: (_) => _elegirPeriodo(periodo),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Del ${_fecha(reporte.desde)} al ${_fecha(reporte.hasta)}',
              style: texto.bodySmall,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _Indicador('Ventas', formatearPesos(reporte.total.monto)),
                _Indicador('Entregas', '${reporte.total.ventas}'),
                _Indicador('Unidades', '${reporte.total.unidades}'),
                _Indicador(
                  'Promedio por venta',
                  formatearPesos(reporte.total.promedio),
                ),
                _Indicador(
                  'Por cobrar',
                  formatearPesos(reporte.porCobrar.monto),
                  alerta: reporte.porCobrar.monto > 0,
                ),
                _Indicador(
                  'No entregados',
                  '${reporte.noEntregados}',
                  alerta: reporte.noEntregados > 0,
                ),
              ],
            ),
            if (reporte.ventas.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No hay ventas en este periodo.',
                  textAlign: TextAlign.center,
                ),
              )
            else ...[
              _Seccion(
                titulo: 'Por vendedor',
                filas: [for (final e in vendedores) (_nombre(e.key), e.value)],
              ),
              _Seccion(
                titulo: 'Por producto',
                porUnidades: true,
                filas: [for (final e in productos) (e.key, e.value)],
              ),
              _Seccion(
                titulo: 'Por forma de pago',
                filas: [for (final e in pagos) (e.key.etiqueta, e.value)],
              ),
              _Seccion(
                titulo: 'Por día',
                filas: [
                  for (final e in reporte.porDia.entries)
                    (_fecha(DateTime.parse(e.key)), e.value),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actividad() {
    final eventos = _eventos;
    if (_errorEventos != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_errorEventos!, textAlign: TextAlign.center),
        ),
      );
    }
    if (eventos == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (eventos.isEmpty) {
      return const Center(child: Text('Todavía no hay actividad registrada.'));
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: eventos.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final evento = eventos[i];
            final cambios = evento.cambios;
            return ListTile(
              dense: true,
              leading: Icon(switch (evento.accion) {
                'insert' => Icons.add_circle_outline,
                'delete' => Icons.remove_circle_outline,
                _ => Icons.edit_outlined,
              }),
              title: Text(
                '${_accion(evento.accion)} en ${evento.tabla.replaceAll('_', ' ')}'
                ' · ${evento.registroId}',
              ),
              subtitle: Text(
                '${evento.usuario.isEmpty ? 'Sistema' : _nombre(evento.usuario)}'
                ' · ${_fechaHora(evento.fecha)}'
                '${cambios.isEmpty ? '' : '\nCambió: ${cambios.join(', ')}'}',
              ),
            );
          },
        ),
      ),
    );
  }

  static String _accion(String accion) => switch (accion) {
    'insert' => 'Alta',
    'delete' => 'Borrado',
    _ => 'Cambio',
  };

  static String _fecha(DateTime fecha) {
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(fecha.day)}/${dos(fecha.month)}/${fecha.year}';
  }

  static String _fechaHora(DateTime fecha) {
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${_fecha(fecha)} ${dos(fecha.hour)}:${dos(fecha.minute)}';
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador(this.etiqueta, this.valor, {this.alerta = false});

  final String etiqueta;
  final String valor;
  final bool alerta;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return SizedBox(
      width: 200,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etiqueta, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(
                valor,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: alerta ? colores.error : null,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({
    required this.titulo,
    required this.filas,
    this.porUnidades = false,
  });

  final String titulo;
  final List<(String, TotalVentas)> filas;

  /// La barra compara unidades en vez de montos.
  final bool porUnidades;

  @override
  Widget build(BuildContext context) {
    final maximo = filas.fold(
      0,
      (mayor, f) => [
        mayor,
        porUnidades ? f.$2.unidades : f.$2.monto,
      ].reduce((a, b) => a > b ? a : b),
    );
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final (nombre, total) in filas)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(nombre, overflow: TextOverflow.ellipsis),
                        ),
                        Text(
                          '${total.ventas} ventas · ${total.unidades} u. · '
                          '${formatearPesos(total.monto)}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: maximo == 0
                          ? 0
                          : (porUnidades ? total.unidades : total.monto) /
                                maximo,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
