import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:network_route_manager/models/network_interface.dart';
import 'package:network_route_manager/models/route_entry.dart';
import 'package:network_route_manager/pages/home_page.dart';
import 'package:network_route_manager/services/network_service.dart';
import 'package:network_route_manager/services/route_service.dart';
import 'package:network_route_manager/services/storage_service.dart';

class _FakeNetworkService extends NetworkService {
  final bool admin;
  final List<NetworkInterface> interfaces;

  _FakeNetworkService({required this.admin, required this.interfaces});

  @override
  Future<bool> isAdministrator() async => admin;

  @override
  Future<List<NetworkInterface>> getInterfaces() async => interfaces;
}

class _FakeRouteService extends RouteService {
  final List<ActiveRoute> activeRoutes;

  _FakeRouteService({required this.activeRoutes});

  @override
  Future<List<ActiveRoute>> getActiveRoutes() async => activeRoutes;
}

class _FakeStorageService extends StorageService {
  List<RouteEntry> entries;

  _FakeStorageService(this.entries);

  @override
  Future<List<RouteEntry>> loadEntries() async => List.of(entries);

  @override
  Future<void> saveEntries(List<RouteEntry> entries) async {
    this.entries = List.of(entries);
  }
}

void main() {
  group('RouteService IPv4 & topology', () {
    test('validates IPv4 addresses strictly', () {
      expect(RouteService.validateIpv4('192.168.20.50'), isNull);
      expect(RouteService.validateIpv4('10.0.0.1'), isNull);
      expect(RouteService.validateIpv4(''), isNotNull);
      expect(RouteService.validateIpv4('192.168.20'), isNotNull);
      expect(RouteService.validateIpv4('192.168.20.256'), isNotNull);
      expect(RouteService.validateIpv4('192.168.01.1'), isNotNull);
      expect(RouteService.validateIpv4('0.0.0.0'), isNotNull);
      expect(RouteService.validateIpv4('0.0.0.0', allowZero: true), isNull);
      expect(RouteService.validateIpv4('255.255.255.255'), isNotNull);
    });

    test('detects subnet membership accurately', () {
      expect(
        RouteService.isIpInSubnet('172.16.46.100', '172.16.46.36', 21),
        isTrue,
      );
      expect(
        RouteService.isIpInSubnet('172.16.40.1', '172.16.46.36', 21),
        isTrue,
      );
      expect(
        RouteService.isIpInSubnet('192.168.20.50', '172.16.46.36', 21),
        isFalse,
      );
    });

    test('resolves direct vs gateway route based on topology', () {
      const wifi = NetworkInterface(
        index: 12,
        name: 'Wi-Fi',
        description: 'Intel Wi-Fi',
        ipv4Address: '172.16.46.36',
        prefixLength: 21,
        gateway: '172.16.47.253',
        status: 'Up',
      );
      const hostOnly = NetworkInterface(
        index: 17,
        name: 'Ethernet 2',
        description: 'VirtualBox',
        ipv4Address: '192.168.56.1',
        prefixLength: 24,
        gateway: null,
        status: 'Up',
      );

      // External IP on interface with gateway -> uses gateway
      expect(
        RouteService.resolveEffectiveGateway(
          destinationIp: '192.168.20.50',
          interface: wifi,
        ),
        '172.16.47.253',
      );

      // On-link IP on same subnet -> direct interface 0.0.0.0
      expect(
        RouteService.resolveEffectiveGateway(
          destinationIp: '172.16.46.99',
          interface: wifi,
        ),
        '0.0.0.0',
      );

      // Interface without gateway -> direct interface 0.0.0.0
      expect(
        RouteService.resolveEffectiveGateway(
          destinationIp: '10.10.10.10',
          interface: hostOnly,
        ),
        '0.0.0.0',
      );
    });

    test('builds Windows route command arguments correctly', () {
      expect(
        RouteService.buildAddRouteArgs(
          destinationIp: '192.168.20.50',
          interfaceIndex: 12,
          effectiveGateway: '192.168.20.1',
          routeType: RouteType.temporary,
        ),
        [
          'add',
          '192.168.20.50',
          'mask',
          '255.255.255.255',
          '192.168.20.1',
          'IF',
          '12',
        ],
      );

      expect(
        RouteService.buildAddRouteArgs(
          destinationIp: '192.168.20.50',
          interfaceIndex: 15,
          effectiveGateway: '0.0.0.0',
          routeType: RouteType.persistent,
        ),
        [
          '-p',
          'add',
          '192.168.20.50',
          'mask',
          '255.255.255.255',
          '0.0.0.0',
          'IF',
          '15',
        ],
      );

      expect(RouteService.buildDeleteRouteArgs('192.168.20.50'), [
        'delete',
        '192.168.20.50',
      ]);
    });

    test('matches active vs inactive associations', () {
      const entry = RouteEntry(
        id: '1',
        description: 'ERP',
        destinationIp: '192.168.20.50',
        interfaceName: 'Wi-Fi',
        interfaceIndex: 12,
        gateway: '172.16.47.253',
        routeType: RouteType.persistent,
      );

      expect(
        RouteService.isEntryActive(entry, const [
          ActiveRoute(
            interfaceIndex: 12,
            destinationPrefix: '192.168.20.50/32',
            nextHop: '172.16.47.253',
            metric: 1,
          ),
        ]),
        isTrue,
      );

      expect(
        RouteService.isEntryActive(entry, const [
          ActiveRoute(
            interfaceIndex: 15,
            destinationPrefix: '192.168.20.50/32',
            nextHop: '172.16.47.253',
            metric: 1,
          ),
        ]),
        isFalse,
      );
    });
  });

  group('StorageService', () {
    test('saves and loads route entries as JSON', () async {
      final tempDir = await Directory.systemTemp.createTemp('nrm_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final storage = StorageService(baseDirectory: tempDir);
      expect(await storage.loadEntries(), isEmpty);

      const entries = [
        RouteEntry(
          id: '100',
          description: 'Servidor Interno',
          destinationIp: '10.20.30.40',
          interfaceName: 'Ethernet',
          interfaceIndex: 5,
          gateway: '10.0.0.1',
          routeType: RouteType.persistent,
        ),
      ];

      await storage.saveEntries(entries);
      final loaded = await storage.loadEntries();
      expect(loaded, hasLength(1));
      expect(loaded.first.description, 'Servidor Interno');
      expect(loaded.first.destinationIp, '10.20.30.40');
      expect(loaded.first.interfaceIndex, 5);
      expect(loaded.first.routeType, RouteType.persistent);
    });
  });

  group('HomePage widget', () {
    testWidgets('displays associations with Ativa and Inativa statuses', (
      tester,
    ) async {
      final storage = _FakeStorageService(const [
        RouteEntry(
          id: '1',
          description: 'ERP Corporativo',
          destinationIp: '10.10.10.10',
          interfaceName: 'Wi-Fi',
          interfaceIndex: 12,
          gateway: '172.16.47.253',
          routeType: RouteType.persistent,
        ),
        RouteEntry(
          id: '2',
          description: 'VM Local',
          destinationIp: '192.168.56.101',
          interfaceName: 'Ethernet 2',
          interfaceIndex: 17,
          gateway: '0.0.0.0',
          routeType: RouteType.temporary,
        ),
      ]);

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            themeMode: ThemeMode.light,
            onToggleTheme: () {},
            networkService: _FakeNetworkService(
              admin: false,
              interfaces: const [
                NetworkInterface(
                  index: 12,
                  name: 'Wi-Fi',
                  description: 'Intel Wi-Fi',
                  ipv4Address: '172.16.46.36',
                  prefixLength: 21,
                  gateway: '172.16.47.253',
                  status: 'Up',
                ),
                NetworkInterface(
                  index: 17,
                  name: 'Ethernet 2',
                  description: 'VirtualBox',
                  ipv4Address: '192.168.56.1',
                  prefixLength: 24,
                  status: 'Up',
                ),
              ],
            ),
            routeService: _FakeRouteService(
              activeRoutes: const [
                ActiveRoute(
                  interfaceIndex: 12,
                  destinationPrefix: '10.10.10.10/32',
                  nextHop: '172.16.47.253',
                  metric: 1,
                  isPersistent: true,
                ),
              ],
            ),
            storageService: storage,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Network Route Manager'), findsOneWidget);
      expect(find.text('Usuário padrão (UAC)'), findsOneWidget);
      expect(find.text('ERP Corporativo'), findsOneWidget);
      expect(find.text('VM Local'), findsOneWidget);
      expect(find.text('Ativa'), findsOneWidget);
      expect(find.text('Inativa'), findsOneWidget);

      // Open the Nova associação dialog and verify interface info & validation
      await tester.tap(find.text('Nova associação'));
      await tester.pumpAndSettle();

      expect(find.text('Informações da interface selecionada'), findsOneWidget);
      expect(find.text('172.16.46.36/21'), findsOneWidget);
    });
  });
}
