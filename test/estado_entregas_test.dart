import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/main.dart';
import 'package:ruteando_app/services/supabase_rest_service.dart';

import 'falso_supabase.dart';

const _empresa = 'empresa_vinculada_usuario_local';

void _supabase(Map<String, List<Map<String, dynamic>>> tablas) {
  final anterior = FalsoSupabase(tablas).instalar();
  addTearDown(() => supabaseRest = anterior);
}

Map<String, dynamic> _ruta(List<String> estados) => {
  'rutaId': 'ruta-1',
  'repartidorEmail': 'local',
  'origen': 'Pasaje Chilco 70, Curauma, Chile',
  'estadoRecorrido': 'En curso',
  'fechaInicio': '2026-12-17T09:00:00',
  'paradas': [
    for (var i = 0; i < estados.length; i++)
      {'texto': 'Parada ${i + 1}', 'estado': estados[i]},
  ],
};

void main() {
  testWidgets('muestra la ruta en curso con las entregas ya hechas', (
    tester,
  ) async {
    _supabase({
      'rutas_asignadas': [
        {
          'id': 'local',
          'ruta': _ruta(['Entregado', 'Entregado', 'En camino', 'Pendiente']),
        },
      ],
      'historial_rutas_terminadas': [
        {'id': _empresa, 'lista': []},
      ],
    });

    await tester.pumpWidget(const MaterialApp(home: PantallaEstadoEntregas()));
    await tester.pumpAndSettle();

    expect(find.text('Sin entregas registradas'), findsNothing);
    expect(find.text('En curso'), findsOneWidget);
    expect(find.text('2 entregadas'), findsOneWidget);
  });

  testWidgets('sin entregas en la ruta en curso sigue vacio', (tester) async {
    _supabase({
      'rutas_asignadas': [
        {
          'id': 'local',
          'ruta': _ruta(['En camino', 'Pendiente']),
        },
      ],
      'historial_rutas_terminadas': [
        {'id': _empresa, 'lista': []},
      ],
    });

    await tester.pumpWidget(const MaterialApp(home: PantallaEstadoEntregas()));
    await tester.pumpAndSettle();

    expect(find.text('Sin entregas registradas'), findsOneWidget);
  });
}
