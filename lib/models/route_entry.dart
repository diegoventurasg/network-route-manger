/// Persistence mode of a Windows static route.
enum RouteType {
  temporary,
  persistent;

  String get label => switch (this) {
    RouteType.temporary => 'Temporária',
    RouteType.persistent => 'Persistente',
  };

  static RouteType fromString(String? value) {
    return switch (value) {
      'persistent' => RouteType.persistent,
      _ => RouteType.temporary,
    };
  }
}

/// Active route entry read from the Windows IPv4 routing table.
class ActiveRoute {
  final int interfaceIndex;
  final String destinationPrefix;
  final String nextHop;
  final int metric;
  final bool isPersistent;

  const ActiveRoute({
    required this.interfaceIndex,
    required this.destinationPrefix,
    required this.nextHop,
    required this.metric,
    this.isPersistent = false,
  });

  String get destinationIp {
    final slash = destinationPrefix.indexOf('/');
    return slash == -1
        ? destinationPrefix
        : destinationPrefix.substring(0, slash);
  }

  int get prefixLength {
    final slash = destinationPrefix.indexOf('/');
    if (slash == -1) return 32;
    return int.tryParse(destinationPrefix.substring(slash + 1)) ?? 32;
  }

  bool get isHostRoute => prefixLength == 32;
}

/// User-managed IP-to-interface association saved locally.
class RouteEntry {
  final String id;
  final String description;
  final String destinationIp;
  final String interfaceName;
  final int interfaceIndex;
  final String gateway;
  final RouteType routeType;

  const RouteEntry({
    required this.id,
    required this.description,
    required this.destinationIp,
    required this.interfaceName,
    required this.interfaceIndex,
    required this.gateway,
    required this.routeType,
  });

  bool get usesDirectInterface =>
      gateway.trim().isEmpty || gateway.trim() == '0.0.0.0';

  String get displayGateway =>
      usesDirectInterface ? 'Direto (0.0.0.0)' : gateway;

  RouteEntry copyWith({
    String? id,
    String? description,
    String? destinationIp,
    String? interfaceName,
    int? interfaceIndex,
    String? gateway,
    RouteType? routeType,
  }) {
    return RouteEntry(
      id: id ?? this.id,
      description: description ?? this.description,
      destinationIp: destinationIp ?? this.destinationIp,
      interfaceName: interfaceName ?? this.interfaceName,
      interfaceIndex: interfaceIndex ?? this.interfaceIndex,
      gateway: gateway ?? this.gateway,
      routeType: routeType ?? this.routeType,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'description': description,
      'destinationIp': destinationIp,
      'interfaceName': interfaceName,
      'interfaceIndex': interfaceIndex,
      'gateway': gateway,
      'routeType': routeType.name,
    };
  }

  factory RouteEntry.fromJson(Map<String, dynamic> json) {
    return RouteEntry(
      id:
          (json['id'] as String?) ??
          '${json['destinationIp']}_${json['interfaceIndex']}',
      description: (json['description'] as String?) ?? '',
      destinationIp: (json['destinationIp'] as String?) ?? '',
      interfaceName: (json['interfaceName'] as String?) ?? '',
      interfaceIndex: (json['interfaceIndex'] as num?)?.toInt() ?? 0,
      gateway: (json['gateway'] as String?) ?? '',
      routeType: RouteType.fromString(json['routeType'] as String?),
    );
  }
}
