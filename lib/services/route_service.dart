import 'dart:convert';
import 'dart:io';

import '../models/network_interface.dart';
import '../models/route_entry.dart';
import 'network_service.dart';

/// Exception thrown when a Windows routing command fails or is cancelled.
class RouteCommandException implements Exception {
  final String message;
  final bool cancelledByUser;

  const RouteCommandException(this.message, {this.cancelledByUser = false});

  @override
  String toString() => message;
}

/// Manages querying, adding and deleting Windows IPv4 static routes.
class RouteService {
  /// Validates an IPv4 address string. Returns an error message or null if valid.
  static String? validateIpv4(String value, {bool allowZero = false}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'Informe um endereço IPv4.';
    }

    final parts = trimmed.split('.');
    if (parts.length != 4) {
      return 'Endereço IPv4 inválido (use o formato x.x.x.x).';
    }

    for (final part in parts) {
      if (part.isEmpty || part.length > 3) {
        return 'Endereço IPv4 inválido.';
      }
      if (part.length > 1 && part.startsWith('0')) {
        return 'Octeto IPv4 não pode conter zero à esquerda.';
      }
      final num = int.tryParse(part);
      if (num == null || num < 0 || num > 255) {
        return 'Cada octeto deve estar entre 0 e 255.';
      }
    }

    if (!allowZero && trimmed == '0.0.0.0') {
      return '0.0.0.0 não é um IP de destino válido.';
    }
    if (trimmed == '255.255.255.255') {
      return '255.255.255.255 não é um IP de destino válido.';
    }

    return null;
  }

  /// Converts a valid IPv4 string to an unsigned 32-bit integer.
  static int? ipv4ToInt(String ip) {
    final parts = ip.trim().split('.');
    if (parts.length != 4) return null;
    var value = 0;
    for (final part in parts) {
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return null;
      value = (value << 8) | octet;
    }
    return value & 0xFFFFFFFF;
  }

  /// Checks whether [ip] belongs to the same subnet as [subnetIp]/[prefixLength].
  static bool isIpInSubnet(String ip, String subnetIp, int prefixLength) {
    if (prefixLength < 0 || prefixLength > 32) return false;
    final ipInt = ipv4ToInt(ip);
    final netInt = ipv4ToInt(subnetIp);
    if (ipInt == null || netInt == null) return false;
    if (prefixLength == 0) return true;
    final mask = (0xFFFFFFFF << (32 - prefixLength)) & 0xFFFFFFFF;
    return (ipInt & mask) == (netInt & mask);
  }

  /// Resolves the effective gateway (`0.0.0.0` for direct interface association,
  /// or the gateway IP when routing off-subnet).
  static String resolveEffectiveGateway({
    required String destinationIp,
    required NetworkInterface interface,
    String? customGateway,
  }) {
    final candidate = (customGateway ?? interface.gateway ?? '').trim();
    if (candidate.isEmpty || candidate == '0.0.0.0') {
      return '0.0.0.0';
    }

    // If destination is on-link in the selected interface's local subnet,
    // bind directly to the interface without traversing a gateway.
    if (interface.ipv4Address != null && interface.prefixLength != null) {
      if (isIpInSubnet(
        destinationIp,
        interface.ipv4Address!,
        interface.prefixLength!,
      )) {
        return '0.0.0.0';
      }
    }

    return candidate;
  }

  /// Builds the `route.exe` arguments for adding a `/32` host route.
  static List<String> buildAddRouteArgs({
    required String destinationIp,
    required int interfaceIndex,
    required String effectiveGateway,
    required RouteType routeType,
  }) {
    final gateway = effectiveGateway.trim().isEmpty
        ? '0.0.0.0'
        : effectiveGateway.trim();
    return [
      if (routeType == RouteType.persistent) '-p',
      'add',
      destinationIp.trim(),
      'mask',
      '255.255.255.255',
      gateway,
      'IF',
      '$interfaceIndex',
    ];
  }

  /// Builds the `route.exe` arguments for deleting a route by destination IP.
  static List<String> buildDeleteRouteArgs(String destinationIp) {
    return ['delete', destinationIp.trim()];
  }

  /// Checks whether [entry] matches an active `/32` route in [activeRoutes].
  static bool isEntryActive(RouteEntry entry, List<ActiveRoute> activeRoutes) {
    final expectedNextHop = entry.usesDirectInterface
        ? '0.0.0.0'
        : entry.gateway.trim();
    return activeRoutes.any((route) {
      return route.isHostRoute &&
          route.destinationIp == entry.destinationIp.trim() &&
          route.interfaceIndex == entry.interfaceIndex &&
          route.nextHop == expectedNextHop;
    });
  }

  /// Queries the Windows IPv4 routing table (without requiring elevation).
  Future<List<ActiveRoute>> getActiveRoutes() async {
    final result = await NetworkService.runPowerShell(r'''
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$persistent = @{}
Get-NetRoute -AddressFamily IPv4 -PolicyStore PersistentStore -ErrorAction SilentlyContinue | ForEach-Object {
  $key = "$($_.InterfaceIndex)|$($_.DestinationPrefix)|$($_.NextHop)"
  $persistent[$key] = $true
}
$routes = @(Get-NetRoute -AddressFamily IPv4 -PolicyStore ActiveStore -ErrorAction SilentlyContinue | ForEach-Object {
  $key = "$($_.InterfaceIndex)|$($_.DestinationPrefix)|$($_.NextHop)"
  [PSCustomObject]@{
    interfaceIndex = [int]$_.InterfaceIndex
    destinationPrefix = [string]$_.DestinationPrefix
    nextHop = [string]$_.NextHop
    metric = [int]$_.RouteMetric
    isPersistent = [bool]$persistent.ContainsKey($key)
  }
})
ConvertTo-Json -InputObject @($routes) -Compress
''');

    if (result.exitCode != 0) {
      throw RouteCommandException(
        'Não foi possível consultar a tabela de rotas: ${result.stderr.toString().trim()}',
      );
    }

    final raw = result.stdout.toString().trim();
    if (raw.isEmpty || raw == 'null') return [];

    final decoded = jsonDecode(raw);
    final List<dynamic> items = decoded is List ? decoded : [decoded];
    return items.whereType<Map<String, dynamic>>().map((json) {
      return ActiveRoute(
        interfaceIndex: (json['interfaceIndex'] as num).toInt(),
        destinationPrefix: (json['destinationPrefix'] as String?) ?? '',
        nextHop: (json['nextHop'] as String?) ?? '0.0.0.0',
        metric: (json['metric'] as num?)?.toInt() ?? 0,
        isPersistent: (json['isPersistent'] as bool?) ?? false,
      );
    }).toList();
  }

  /// Adds a Windows `/32` static route, requesting UAC elevation if needed.
  Future<void> addRoute({
    required String destinationIp,
    required int interfaceIndex,
    required String effectiveGateway,
    required RouteType routeType,
    required bool isAdmin,
  }) async {
    final args = buildAddRouteArgs(
      destinationIp: destinationIp,
      interfaceIndex: interfaceIndex,
      effectiveGateway: effectiveGateway,
      routeType: routeType,
    );
    await _runRouteCommand(args, isAdmin: isAdmin);
  }

  /// Removes a Windows route by destination IP, requesting UAC elevation if needed.
  Future<void> deleteRoute({
    required String destinationIp,
    required bool isAdmin,
  }) async {
    final args = buildDeleteRouteArgs(destinationIp);
    await _runRouteCommand(args, isAdmin: isAdmin);
  }

  /// Replaces an existing route in a single UAC prompt when not elevated.
  Future<void> replaceRoute({
    required String oldDestinationIp,
    required String newDestinationIp,
    required int interfaceIndex,
    required String effectiveGateway,
    required RouteType routeType,
    required bool isAdmin,
  }) async {
    final deleteArgs = buildDeleteRouteArgs(oldDestinationIp);
    final addArgs = buildAddRouteArgs(
      destinationIp: newDestinationIp,
      interfaceIndex: interfaceIndex,
      effectiveGateway: effectiveGateway,
      routeType: routeType,
    );

    if (isAdmin) {
      // Ignore delete error if the old route was already absent.
      await Process.run(
        'route',
        deleteArgs,
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      );
      await _runRouteCommand(addArgs, isAdmin: true);
      return;
    }

    final cmdLine =
        'route ${deleteArgs.join(' ')} >nul 2>&1 & route ${addArgs.join(' ')}';
    final escapedCmd = cmdLine.replaceAll("'", "''");

    final script =
        '''
\$ProgressPreference = 'SilentlyContinue'
try {
  \$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', '$escapedCmd') -Verb RunAs -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
  if (\$null -eq \$p) { exit 1 }
  exit \$p.ExitCode
} catch [System.ComponentModel.Win32Exception] {
  if (\$_.Exception.NativeErrorCode -eq 1223) {
    [Console]::Error.WriteLine('UAC_CANCELLED')
    exit 1223
  }
  [Console]::Error.WriteLine(\$_.Exception.Message)
  exit 1
} catch {
  [Console]::Error.WriteLine(\$_.Exception.Message)
  exit 1
}
''';

    final result = await NetworkService.runPowerShell(script);
    if (result.exitCode == 1223 ||
        result.stderr.toString().contains('UAC_CANCELLED')) {
      throw const RouteCommandException(
        'Operação cancelada pelo usuário no controle de conta (UAC).',
        cancelledByUser: true,
      );
    }

    if (result.exitCode != 0) {
      final err = result.stderr.toString().trim();
      throw RouteCommandException(
        err.isNotEmpty
            ? 'Falha ao atualizar rota: $err'
            : 'Falha ao atualizar rota (código ${result.exitCode}).',
      );
    }
  }

  Future<void> _runRouteCommand(
    List<String> args, {
    required bool isAdmin,
  }) async {
    if (isAdmin) {
      final result = await Process.run(
        'route',
        args,
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      );
      if (result.exitCode != 0) {
        final details = [
          result.stderr.toString().trim(),
          result.stdout.toString().trim(),
        ].where((s) => s.isNotEmpty).join(' ');
        throw RouteCommandException(
          details.isNotEmpty
              ? 'Falha ao executar route ${args.join(' ')}: $details'
              : 'Falha ao executar route ${args.join(' ')} (código ${result.exitCode}).',
        );
      }
      return;
    }

    final quotedArgs = args
        .map((arg) => "'${arg.replaceAll("'", "''")}'")
        .join(', ');

    final script =
        '''
\$ProgressPreference = 'SilentlyContinue'
try {
  \$p = Start-Process -FilePath 'route.exe' -ArgumentList @($quotedArgs) -Verb RunAs -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
  if (\$null -eq \$p) { exit 1 }
  exit \$p.ExitCode
} catch [System.ComponentModel.Win32Exception] {
  if (\$_.Exception.NativeErrorCode -eq 1223) {
    [Console]::Error.WriteLine('UAC_CANCELLED')
    exit 1223
  }
  [Console]::Error.WriteLine(\$_.Exception.Message)
  exit 1
} catch {
  [Console]::Error.WriteLine(\$_.Exception.Message)
  exit 1
}
''';

    final result = await NetworkService.runPowerShell(script);
    if (result.exitCode == 1223 ||
        result.stderr.toString().contains('UAC_CANCELLED')) {
      throw const RouteCommandException(
        'Operação cancelada pelo usuário no controle de conta (UAC).',
        cancelledByUser: true,
      );
    }

    if (result.exitCode != 0) {
      final err = result.stderr.toString().trim();
      throw RouteCommandException(
        err.isNotEmpty
            ? 'Falha ao executar comando elevado (route ${args.join(' ')}): $err'
            : 'Falha ao aplicar rota (código ${result.exitCode}). Verifique se a rota já existe ou se o gateway é válido.',
      );
    }
  }
}
