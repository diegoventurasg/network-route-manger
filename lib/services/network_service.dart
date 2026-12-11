import 'dart:convert';
import 'dart:io';

import '../models/network_interface.dart';

/// Queries Windows network interfaces and privilege level via PowerShell.
class NetworkService {
  /// Encodes a PowerShell script as UTF-16LE Base64 for `-EncodedCommand`.
  static String encodePowerShellCommand(String script) {
    final units = script.codeUnits;
    final bytes = <int>[];
    for (final unit in units) {
      bytes.add(unit & 0xFF);
      bytes.add((unit >> 8) & 0xFF);
    }
    return base64Encode(bytes);
  }

  /// Runs a PowerShell script cleanly without shell-quoting issues.
  static Future<ProcessResult> runPowerShell(String script) {
    return Process.run(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        encodePowerShellCommand(script),
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }

  /// Checks whether the current process has Windows Administrator privileges.
  Future<bool> isAdministrator() async {
    try {
      final result = await runPowerShell(r'''
$ProgressPreference = 'SilentlyContinue'
$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
''');
      if (result.exitCode != 0) return false;
      return result.stdout.toString().trim().toLowerCase() == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Lists Windows network interfaces with IPv4 address, default gateway and status.
  Future<List<NetworkInterface>> getInterfaces() async {
    final result = await runPowerShell(r'''
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue)
$gws = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
$adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | ForEach-Object {
  $idx = $_.ifIndex
  $ip = $ips | Where-Object { $_.InterfaceIndex -eq $idx } | Sort-Object { $_.IPAddress -like '169.254.*' } | Select-Object -First 1
  $gw = $gws | Where-Object { $_.InterfaceIndex -eq $idx } | Sort-Object RouteMetric | Select-Object -First 1
  [PSCustomObject]@{
    index = [int]$idx
    name = [string]$_.Name
    description = [string]$_.InterfaceDescription
    status = [string]$_.Status
    ipv4Address = if ($ip) { [string]$ip.IPAddress } else { $null }
    prefixLength = if ($ip) { [int]$ip.PrefixLength } else { $null }
    gateway = if ($gw) { [string]$gw.NextHop } else { $null }
  }
})
ConvertTo-Json -InputObject @($adapters) -Compress
''');

    if (result.exitCode != 0) {
      throw ProcessException(
        'powershell',
        ['Get-NetAdapter'],
        result.stderr.toString().trim(),
        result.exitCode,
      );
    }

    final raw = result.stdout.toString().trim();
    if (raw.isEmpty || raw == 'null') return [];

    final decoded = jsonDecode(raw);
    final List<dynamic> items = decoded is List ? decoded : [decoded];
    final interfaces = items
        .whereType<Map<String, dynamic>>()
        .map(NetworkInterface.fromJson)
        .toList();

    interfaces.sort((a, b) {
      if (a.isUp != b.isUp) return a.isUp ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return interfaces;
  }
}
