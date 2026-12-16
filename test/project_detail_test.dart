import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hspt_app/screens/home_screen.dart';
import 'package:hspt_app/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final Uint8List _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentPng);
  }
}

void main() {
  testWidgets('tapping a project opens registration details and switchboard map', (tester) async {
    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/projects') {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 1,
                'code': 'PRJ-001',
                'name': '판교 제1변전소',
                'description': '스마트 수배전반 통합 모니터링 사업',
                'status': 'ACTIVE',
                'location_name': '경기도 성남시 분당구 판교로 100',
                'latitude': 37.394726,
                'longitude': 127.111209,
                'start_date': '2026-01-01',
                'end_date': '2026-12-31',
                'role': 'ADMIN',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/projects/1') {
        return http.Response(
          jsonEncode({
            'item': {
              'id': 1,
              'code': 'PRJ-001',
              'name': '판교 제1변전소',
              'description': '스마트 수배전반 통합 모니터링 사업',
              'status': 'ACTIVE',
              'location_name': '경기도 성남시 분당구 판교로 100',
              'latitude': 37.394726,
              'longitude': 127.111209,
              'start_date': '2026-01-01',
              'end_date': '2026-12-31',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/switchboards') {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 10,
                'project_id': 1,
                'panel_code': 'SW-A1',
                'panel_name': 'A동 주배전반',
                'panel_type': '고압배전반',
                'rated_voltage': '22.9kV',
                'rated_current': '600A',
                'location_name': '지하 1층 중앙 전기실',
                'latitude': 37.394900,
                'longitude': 127.111400,
                'manufacturer': 'HSPT',
                'installed_date': '2026-02-15',
                'status': 'NORMAL',
                'notes': '정기 점검 완료',
              },
              {
                'id': 11,
                'project_id': 1,
                'panel_code': 'SW-B2',
                'panel_name': 'B동 보조배전반',
                'panel_type': '저압배전반',
                'rated_voltage': '380V',
                'rated_current': '400A',
                'location_name': '지상 2층 기계실',
                'latitude': null,
                'longitude': null,
                'status': 'WARNING',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/telemetry' || path == '/api/maintenance') {
        return http.Response(
          jsonEncode({'items': []}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('Not Found', 404);
    });

    final apiClient = HsptApiClient(
      baseUrl: 'http://hspt.biz-core.co.kr',
      httpClient: mockClient,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          apiClient: apiClient,
          user: const {'username': 'djkim', 'full_name': '김동진'},
          onLogout: () {},
          mapTileProvider: _FakeTileProvider(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('판교 제1변전소'), findsOneWidget);

    await tester.tap(find.text('판교 제1변전소'));
    await tester.pumpAndSettle();

    expect(find.text('프로젝트 등록 내용'), findsOneWidget);
    expect(find.text('스마트 수배전반 통합 모니터링 사업'), findsOneWidget);
    expect(find.text('경기도 성남시 분당구 판교로 100'), findsOneWidget);
    expect(find.text('2026-01-01 ~ 2026-12-31'), findsOneWidget);

    final listScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('수배전반 위치 지도'),
      200,
      scrollable: listScrollable,
    );
    expect(find.text('수배전반 위치 (2개)'), findsOneWidget);
    expect(find.text('수배전반 위치 지도'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('A동 주배전반'),
      200,
      scrollable: listScrollable,
    );
    expect(find.text('A동 주배전반'), findsOneWidget);
    expect(find.text('지하 1층 중앙 전기실'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('B동 보조배전반'),
      200,
      scrollable: listScrollable,
    );
    expect(find.text('B동 보조배전반'), findsOneWidget);
    expect(find.text('지상 2층 기계실'), findsOneWidget);
  });
}
