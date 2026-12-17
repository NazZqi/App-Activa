import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cliente.dart';
import '../models/pedido.dart';
import 'pedidos_service.dart';
import 'supabase_rest_service.dart';

/// Un cambio del vendedor que no se pudo enviar por falta de señal.
class CambioPendiente {
  const CambioPendiente.completar(this.pedido, CierrePedido this.cierre)
    : motivo = null;

  const CambioPendiente.noEntregado(this.pedido, String this.motivo)
    : cierre = null;

  final Pedido pedido;
  final CierrePedido? cierre;
  final String? motivo;

  Map<String, dynamic> aMapa() => {
    'pedido': pedido.id,
    if (cierre != null) 'cierre': cierreAMapa(cierre!),
    if (motivo != null) 'motivo': motivo,
  };
}

Map<String, dynamic> cierreAMapa(CierrePedido cierre) => {
  'bidones': cierre.bidones,
  'precio': cierre.precio,
  'documento': cierre.documento.valor,
  'forma_pago': cierre.formaPago.valor,
  'productos': [for (final linea in cierre.productos) linea.aMapa()],
  if (cierre.factura != null) ...{
    'factura_rut': cierre.factura!.rut,
    'factura_razon_social': cierre.factura!.razonSocial,
    'factura_giro': cierre.factura!.giro,
  },
};

CierrePedido? cierreDesdeMapa(Map<String, dynamic> mapa) {
  final documento = DocumentoVenta.desdeValor(mapa['documento']);
  final formaPago = FormaPago.desdeValor(mapa['forma_pago']);
  if (documento == null || formaPago == null) return null;
  return CierrePedido(
    bidones: (mapa['bidones'] as num?)?.toInt() ?? 0,
    precio: (mapa['precio'] as num?)?.toInt() ?? 0,
    documento: documento,
    formaPago: formaPago,
    productos: [
      for (final item in (mapa['productos'] as List?) ?? const [])
        if (item is Map)
          LineaProducto.desdeMapa(Map<String, dynamic>.from(item)),
    ],
    factura: documento == DocumentoVenta.factura
        ? DatosFactura(
            rut: mapa['factura_rut']?.toString() ?? '',
            razonSocial: mapa['factura_razon_social']?.toString() ?? '',
            giro: mapa['factura_giro']?.toString() ?? '',
          )
        : null,
  );
}

/// Sin red (no un rechazo de la base): vale la pena reintentar despues.
bool esFaltaDeSenal(Object error) =>
    error is! SupabaseRestException &&
    error is! StateError &&
    error is! ArgumentError &&
    error is! FormatException;

/// Envuelve el repositorio del vendedor: si al cerrar una venta o marcar un
/// "no entregado" no hay señal, el cambio queda guardado en el telefono y se
/// envia solo cuando vuelve la conexion.
class RepositorioConCola implements PedidosRepository {
  RepositorioConCola(this._base, {required this.vendedorEmail});

  final PedidosRepository _base;
  final String vendedorEmail;

  String get _clave => 'cola_offline_${vendedorEmail.toLowerCase().trim()}';

  /// Lo ultimo que se leyo de la base, para seguir trabajando sin señal.
  List<Pedido>? _ultimaLista;
  Future<void>? _sincronizando;

  Future<List<Map<String, dynamic>>> _leerCola() async {
    final prefs = await SharedPreferences.getInstance();
    final texto = prefs.getString(_clave);
    if (texto == null || texto.isEmpty) return [];
    try {
      return [
        for (final item in jsonDecode(texto) as List)
          Map<String, dynamic>.from(item as Map),
      ];
    } catch (e) {
      debugPrint('Cola sin conexion ilegible: $e');
      return [];
    }
  }

  Future<void> _guardarCola(List<Map<String, dynamic>> cola) async {
    final prefs = await SharedPreferences.getInstance();
    if (cola.isEmpty) {
      await prefs.remove(_clave);
    } else {
      await prefs.setString(_clave, jsonEncode(cola));
    }
  }

  /// Cuantos cambios esperan señal para enviarse.
  Future<int> pendientes() async => (await _leerCola()).length;

  Future<void> _encolar(CambioPendiente cambio) async {
    final cola = await _leerCola();
    cola.removeWhere((item) => item['pedido'] == cambio.pedido.id);
    cola.add(cambio.aMapa());
    await _guardarCola(cola);
  }

  /// Envia en orden lo que quedo pendiente. Se detiene en el primer fallo de
  /// red; un cambio que la base rechaza se descarta para no trabar la cola.
  Future<void> sincronizar() => _sincronizando ??= _sincronizar().whenComplete(
    () => _sincronizando = null,
  );

  Future<void> _sincronizar() async {
    final cola = await _leerCola();
    if (cola.isEmpty) return;
    final pedidos = {for (final p in _ultimaLista ?? <Pedido>[]) p.id: p};
    while (cola.isNotEmpty) {
      final item = cola.first;
      final pedido =
          pedidos[item['pedido']] ??
          Pedido(
            id: item['pedido'].toString(),
            vendedorEmail: vendedorEmail,
            cliente: '',
            direccion: '',
            telefono: '',
            zona: '',
            bidonesSolicitados: 1,
            fechaCreacion: DateTime.now(),
          );
      try {
        final cierre = item['cierre'] is Map
            ? cierreDesdeMapa(Map<String, dynamic>.from(item['cierre'] as Map))
            : null;
        if (cierre != null) {
          await _base.completar(pedido, cierre);
        } else {
          await _base.marcarNoEntregado(pedido, '${item['motivo'] ?? ''}');
        }
      } catch (e) {
        if (esFaltaDeSenal(e)) {
          await _guardarCola(cola);
          return;
        }
        debugPrint('La base rechazo un cambio guardado sin señal: $e');
      }
      cola.removeAt(0);
    }
    await _guardarCola(cola);
  }

  /// Aplica a [pedidos] los cambios que aun no llegan a la base.
  Future<List<Pedido>> _conCambiosLocales(List<Pedido> pedidos) async {
    final cola = await _leerCola();
    if (cola.isEmpty) return pedidos;
    final porId = {for (final item in cola) item['pedido']: item};
    return [
      for (final pedido in pedidos)
        if (porId[pedido.id] case final item?)
          item['cierre'] is Map
              ? pedido.copyWith(
                  cierre: cierreDesdeMapa(
                    Map<String, dynamic>.from(item['cierre'] as Map),
                  ),
                  fechaCompletado: DateTime.now(),
                )
              : pedido.copyWith(
                  noEntregado: true,
                  motivoNoEntrega: '${item['motivo'] ?? ''}',
                  fechaNoEntregado: DateTime.now(),
                )
        else
          pedido,
    ];
  }

  @override
  Future<List<Pedido>> listar({String? vendedorEmail}) async {
    await sincronizar();
    try {
      _ultimaLista = await _base.listar(vendedorEmail: vendedorEmail);
    } catch (e) {
      final ultima = _ultimaLista;
      if (ultima == null || !esFaltaDeSenal(e)) rethrow;
      debugPrint('Sin señal: se muestra la ultima lista. $e');
    }
    return _conCambiosLocales(_ultimaLista!);
  }

  @override
  Future<void> completar(Pedido pedido, CierrePedido cierre) async {
    try {
      await _base.completar(pedido, cierre);
    } catch (e) {
      if (!esFaltaDeSenal(e)) rethrow;
      await _encolar(CambioPendiente.completar(pedido, cierre));
    }
  }

  @override
  Future<void> marcarNoEntregado(Pedido pedido, String motivo) async {
    try {
      await _base.marcarNoEntregado(pedido, motivo);
    } catch (e) {
      if (!esFaltaDeSenal(e)) rethrow;
      await _encolar(CambioPendiente.noEntregado(pedido, motivo));
    }
  }

  @override
  Future<void> crear(Pedido pedido) => _base.crear(pedido);

  @override
  Future<void> guardarOrden(List<Pedido> ruta) => _base.guardarOrden(ruta);

  @override
  Future<void> marcarFacturada(Pedido pedido, bool facturada) =>
      _base.marcarFacturada(pedido, facturada);

  @override
  Future<void> eliminar(String id) => _base.eliminar(id);

  @override
  Future<void> reprogramar(Pedido pedido) => _base.reprogramar(pedido);

  @override
  Future<void> actualizarPedido(Pedido pedido) =>
      _base.actualizarPedido(pedido);

  @override
  Future<void> marcarPagado(Pedido pedido, bool pagado) =>
      _base.marcarPagado(pedido, pagado);

  @override
  Future<List<Cliente>> listarClientes() => _base.listarClientes();

  @override
  Future<void> guardarUbicacion(String vendedorEmail, double lat, double lng) =>
      _base.guardarUbicacion(vendedorEmail, lat, lng);

  @override
  Future<Ubicacion?> ubicacion(String vendedorEmail) =>
      _base.ubicacion(vendedorEmail);

  @override
  Future<Map<String, Ubicacion>> ubicaciones(List<String> correos) =>
      _base.ubicaciones(correos);

  @override
  Future<void> actualizarCliente(Cliente cliente) =>
      _base.actualizarCliente(cliente);

  @override
  Future<void> guardarClientes(
    List<Cliente> clientes, {
    bool actualizar = false,
  }) => _base.guardarClientes(clientes, actualizar: actualizar);
}
