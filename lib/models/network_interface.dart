/// Represents a Windows IPv4 network interface discovered from the OS.
class NetworkInterface {
  final int index;
  final String name;
  final String description;
  final String? ipv4Address;
  final int? prefixLength;
  final String? gateway;
  final String status;

  const NetworkInterface({
    required this.index,
    required this.name,
    required this.description,
    this.ipv4Address,
    this.prefixLength,
    this.gateway,
    required this.status,
  });

  bool get isUp {
    final normalized = status.toLowerCase();
    return normalized == 'up' || normalized == 'connected';
  }

  bool get hasGateway =>
      gateway != null && gateway!.trim().isNotEmpty && gateway != '0.0.0.0';

  String get displayAddress {
    if (ipv4Address == null || ipv4Address!.isEmpty) {
      return 'Sem IPv4';
    }
    if (prefixLength != null) {
      return '$ipv4Address/$prefixLength';
    }
    return ipv4Address!;
  }

  factory NetworkInterface.fromJson(Map<String, dynamic> json) {
    return NetworkInterface(
      index: (json['index'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      ipv4Address: json['ipv4Address'] as String?,
      prefixLength: (json['prefixLength'] as num?)?.toInt(),
      gateway: json['gateway'] as String?,
      status: (json['status'] as String?) ?? 'Unknown',
    );
  }
}
