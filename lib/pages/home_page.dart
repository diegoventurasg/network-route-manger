import 'package:flutter/material.dart';

import '../models/network_interface.dart';
import '../models/route_entry.dart';
import '../services/network_service.dart';
import '../services/route_service.dart';
import '../services/storage_service.dart';
import '../widgets/route_form.dart';

/// Main single-screen dashboard for managing Windows IP-to-interface routes.
class HomePage extends StatefulWidget {
  final ThemeMode themeMode;
  final VoidCallback onToggleTheme;
  final NetworkService? networkService;
  final RouteService? routeService;
  final StorageService? storageService;

  const HomePage({
    super.key,
    required this.themeMode,
    required this.onToggleTheme,
    this.networkService,
    this.routeService,
    this.storageService,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final NetworkService _networkService;
  late final RouteService _routeService;
  late final StorageService _storageService;

  List<NetworkInterface> _interfaces = [];
  List<ActiveRoute> _activeRoutes = [];
  List<RouteEntry> _entries = [];
  bool _isAdmin = false;
  bool _isLoading = true;
  bool _isBusy = false;
  bool _onlyHostRoutes = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _networkService = widget.networkService ?? NetworkService();
    _routeService = widget.routeService ?? RouteService();
    _storageService = widget.storageService ?? const StorageService();
    _refreshAll();
  }

  Future<void> _refreshAll() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        _networkService.isAdministrator(),
        _networkService.getInterfaces(),
        _routeService.getActiveRoutes(),
        _storageService.loadEntries(),
      ]);

      if (!mounted) return;
      setState(() {
        _isAdmin = results[0] as bool;
        _interfaces = results[1] as List<NetworkInterface>;
        _activeRoutes = results[2] as List<ActiveRoute>;
        _entries = results[3] as List<RouteEntry>;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    final colors = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? colors.error : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _createAssociation() async {
    if (_isBusy) return;

    final newEntry = await showDialog<RouteEntry>(
      context: context,
      builder: (context) => RouteFormDialog(interfaces: _interfaces),
    );
    if (newEntry == null || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await _routeService.addRoute(
        destinationIp: newEntry.destinationIp,
        interfaceIndex: newEntry.interfaceIndex,
        effectiveGateway: newEntry.gateway,
        routeType: newEntry.routeType,
        isAdmin: _isAdmin,
      );

      final updatedEntries = [..._entries, newEntry];
      await _storageService.saveEntries(updatedEntries);
      final latestRoutes = await _routeService.getActiveRoutes();

      if (!mounted) return;
      setState(() {
        _entries = updatedEntries;
        _activeRoutes = latestRoutes;
      });
      _showSnackBar(
        'Rota para ${newEntry.destinationIp} adicionada com sucesso.',
      );
    } on RouteCommandException catch (e) {
      _showSnackBar(e.message, isError: !e.cancelledByUser);
    } catch (e) {
      _showSnackBar('Erro ao criar associação: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _editAssociation(RouteEntry oldEntry) async {
    if (_isBusy) return;

    final updatedEntry = await showDialog<RouteEntry>(
      context: context,
      builder: (context) =>
          RouteFormDialog(interfaces: _interfaces, initialEntry: oldEntry),
    );
    if (updatedEntry == null || !mounted) return;

    final wasActive = RouteService.isEntryActive(oldEntry, _activeRoutes);
    final routingChanged =
        oldEntry.destinationIp != updatedEntry.destinationIp ||
        oldEntry.interfaceIndex != updatedEntry.interfaceIndex ||
        oldEntry.gateway != updatedEntry.gateway ||
        oldEntry.routeType != updatedEntry.routeType;

    setState(() => _isBusy = true);
    try {
      if (routingChanged || !wasActive) {
        if (wasActive || _hasHostRouteForIp(oldEntry.destinationIp)) {
          await _routeService.replaceRoute(
            oldDestinationIp: oldEntry.destinationIp,
            newDestinationIp: updatedEntry.destinationIp,
            interfaceIndex: updatedEntry.interfaceIndex,
            effectiveGateway: updatedEntry.gateway,
            routeType: updatedEntry.routeType,
            isAdmin: _isAdmin,
          );
        } else {
          await _routeService.addRoute(
            destinationIp: updatedEntry.destinationIp,
            interfaceIndex: updatedEntry.interfaceIndex,
            effectiveGateway: updatedEntry.gateway,
            routeType: updatedEntry.routeType,
            isAdmin: _isAdmin,
          );
        }
      }

      final updatedEntries = _entries
          .map((e) => e.id == oldEntry.id ? updatedEntry : e)
          .toList();
      await _storageService.saveEntries(updatedEntries);
      final latestRoutes = await _routeService.getActiveRoutes();

      if (!mounted) return;
      setState(() {
        _entries = updatedEntries;
        _activeRoutes = latestRoutes;
      });
      _showSnackBar('Associação "${updatedEntry.description}" atualizada.');
    } on RouteCommandException catch (e) {
      _showSnackBar(e.message, isError: !e.cancelledByUser);
    } catch (e) {
      _showSnackBar('Erro ao editar associação: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  bool _hasHostRouteForIp(String ip) {
    return _activeRoutes.any(
      (r) => r.isHostRoute && r.destinationIp == ip.trim(),
    );
  }

  Future<void> _removeAssociation(RouteEntry entry) async {
    if (_isBusy) return;

    final isActive = RouteService.isEntryActive(entry, _activeRoutes);
    var removeLocalRecord = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(isActive ? 'Remover rota' : 'Excluir cadastro'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isActive
                        ? 'Deseja remover a rota estática para ${entry.destinationIp} '
                              '(${entry.description}) da tabela de roteamento do Windows?'
                        : 'A rota para ${entry.destinationIp} (${entry.description}) '
                              'já não está ativa no Windows. Deseja excluir o cadastro local?',
                  ),
                  if (isActive) ...[
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      value: removeLocalRecord,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('Excluir também o cadastro local'),
                      onChanged: (value) {
                        setDialogState(() {
                          removeLocalRecord = value ?? true;
                        });
                      },
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(isActive ? 'Remover' : 'Excluir'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      if (isActive) {
        await _routeService.deleteRoute(
          destinationIp: entry.destinationIp,
          isAdmin: _isAdmin,
        );
      }

      var updatedEntries = _entries;
      if (!isActive || removeLocalRecord) {
        updatedEntries = _entries.where((e) => e.id != entry.id).toList();
        await _storageService.saveEntries(updatedEntries);
      }

      final latestRoutes = await _routeService.getActiveRoutes();
      if (!mounted) return;
      setState(() {
        _entries = updatedEntries;
        _activeRoutes = latestRoutes;
      });

      _showSnackBar(
        isActive
            ? (removeLocalRecord
                  ? 'Rota e cadastro removidos.'
                  : 'Rota removida do Windows. Cadastro mantido como inativo.')
            : 'Cadastro local excluído.',
      );
    } on RouteCommandException catch (e) {
      _showSnackBar(e.message, isError: !e.cancelledByUser);
    } catch (e) {
      _showSnackBar('Erro ao remover: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeCount = _entries
        .where((e) => RouteService.isEntryActive(e, _activeRoutes))
        .length;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Icon(Icons.alt_route_rounded, color: colors.primary),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Network Route Manager',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          _PrivilegeBadge(isAdmin: _isAdmin),
          const SizedBox(width: 8),
          IconButton(
            onPressed: widget.onToggleTheme,
            tooltip: widget.themeMode == ThemeMode.dark
                ? 'Alternar para tema claro'
                : 'Alternar para tema escuro',
            icon: Icon(
              widget.themeMode == ThemeMode.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
          ),
          const SizedBox(width: 4),
          OutlinedButton.icon(
            onPressed: (_isLoading || _isBusy) ? null : _refreshAll,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Atualizar'),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: (_isLoading || _isBusy) ? null : _createAssociation,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Nova associação'),
          ),
          const SizedBox(width: 20),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading || _isBusy)
            const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_errorMessage != null)
                        _ErrorBanner(
                          message: _errorMessage!,
                          onRetry: _refreshAll,
                        ),
                      _AssociationsSection(
                        entries: _entries,
                        activeRoutes: _activeRoutes,
                        activeCount: activeCount,
                        isLoading: _isLoading,
                        isBusy: _isBusy,
                        onCreate: _createAssociation,
                        onEdit: _editAssociation,
                        onRemove: _removeAssociation,
                      ),
                      const SizedBox(height: 16),
                      _InterfacesPanel(interfaces: _interfaces),
                      const SizedBox(height: 12),
                      _WindowsRoutesPanel(
                        routes: _activeRoutes,
                        interfaces: _interfaces,
                        onlyHostRoutes: _onlyHostRoutes,
                        onToggleHostOnly: (value) {
                          setState(() => _onlyHostRoutes = value);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivilegeBadge extends StatelessWidget {
  final bool isAdmin;

  const _PrivilegeBadge({required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bgColor = isAdmin
        ? Colors.green.withValues(alpha: 0.14)
        : colors.surfaceContainerHighest;
    final fgColor = isAdmin
        ? (theme.brightness == Brightness.dark
              ? Colors.green.shade300
              : Colors.green.shade800)
        : colors.onSurfaceVariant;

    return Tooltip(
      message: isAdmin
          ? 'Executando com privilégios de administrador'
          : 'Executando como usuário padrão; operações de rota solicitarão UAC',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isAdmin
                ? Colors.green.withValues(alpha: 0.35)
                : colors.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isAdmin
                  ? Icons.verified_user_outlined
                  : Icons.admin_panel_settings_outlined,
              size: 15,
              color: fgColor,
            ),
            const SizedBox(width: 6),
            Text(
              isAdmin ? 'Administrador' : 'Usuário padrão (UAC)',
              style: theme.textTheme.labelMedium?.copyWith(
                color: fgColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: colors.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Tentar novamente')),
        ],
      ),
    );
  }
}

class _AssociationsSection extends StatelessWidget {
  final List<RouteEntry> entries;
  final List<ActiveRoute> activeRoutes;
  final int activeCount;
  final bool isLoading;
  final bool isBusy;
  final VoidCallback onCreate;
  final ValueChanged<RouteEntry> onEdit;
  final ValueChanged<RouteEntry> onRemove;

  const _AssociationsSection({
    required this.entries,
    required this.activeRoutes,
    required this.activeCount,
    required this.isLoading,
    required this.isBusy,
    required this.onCreate,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Associações de rotas',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 10),
                if (entries.isNotEmpty)
                  Text(
                    '$activeCount de ${entries.length} ativa(s)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (isLoading && entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: Text('Consultando interfaces e rotas...')),
              )
            else if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    Icon(Icons.route_outlined, size: 40, color: colors.outline),
                    const SizedBox(height: 12),
                    Text(
                      'Nenhuma associação cadastrada',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Cadastre um endereço IPv4 para direcioná-lo por uma interface específica.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: isBusy ? null : onCreate,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Nova associação'),
                    ),
                  ],
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: DataTable(
                        columnSpacing: 24,
                        headingRowHeight: 42,
                        dataRowMinHeight: 48,
                        dataRowMaxHeight: 56,
                        columns: const [
                          DataColumn(label: Text('Descrição')),
                          DataColumn(label: Text('IP de destino')),
                          DataColumn(label: Text('Interface')),
                          DataColumn(label: Text('Gateway')),
                          DataColumn(label: Text('Tipo')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Ações')),
                        ],
                        rows: entries.map((entry) {
                          final isActive = RouteService.isEntryActive(
                            entry,
                            activeRoutes,
                          );
                          return DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  entry.description,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  '${entry.destinationIp} /32',
                                  style: const TextStyle(
                                    fontFamily: 'Consolas',
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  '${entry.interfaceName} (IF ${entry.interfaceIndex})',
                                ),
                              ),
                              DataCell(
                                Text(
                                  entry.displayGateway,
                                  style: TextStyle(
                                    fontFamily: entry.usesDirectInterface
                                        ? null
                                        : 'Consolas',
                                  ),
                                ),
                              ),
                              DataCell(Text(entry.routeType.label)),
                              DataCell(_StatusIndicator(isActive: isActive)),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Editar',
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 19,
                                      ),
                                      onPressed: isBusy
                                          ? null
                                          : () => onEdit(entry),
                                    ),
                                    IconButton(
                                      tooltip: 'Remover',
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 19,
                                        color: colors.error,
                                      ),
                                      onPressed: isBusy
                                          ? null
                                          : () => onRemove(entry),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusIndicator extends StatelessWidget {
  final bool isActive;

  const _StatusIndicator({required this.isActive});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dotColor = isActive
        ? (theme.brightness == Brightness.dark
              ? Colors.green.shade400
              : Colors.green.shade600)
        : colors.outline;
    final textColor = isActive ? colors.onSurface : colors.onSurfaceVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          isActive ? 'Ativa' : 'Inativa',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: textColor,
            fontWeight: isActive ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

class _InterfacesPanel extends StatelessWidget {
  final List<NetworkInterface> interfaces;

  const _InterfacesPanel({required this.interfaces});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.settings_ethernet_rounded, size: 20),
        title: Text(
          'Interfaces de rede (${interfaces.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          'Adaptadores detectados com índice, IPv4 e gateway padrão',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        children: [
          if (interfaces.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Nenhuma interface detectada.'),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      columnSpacing: 24,
                      headingRowHeight: 38,
                      dataRowMinHeight: 42,
                      dataRowMaxHeight: 48,
                      columns: const [
                        DataColumn(label: Text('Índice')),
                        DataColumn(label: Text('Interface')),
                        DataColumn(label: Text('Descrição')),
                        DataColumn(label: Text('IPv4')),
                        DataColumn(label: Text('Gateway padrão')),
                        DataColumn(label: Text('Estado')),
                      ],
                      rows: interfaces.map((iface) {
                        return DataRow(
                          cells: [
                            DataCell(Text('${iface.index}')),
                            DataCell(
                              Text(
                                iface.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            DataCell(Text(iface.description)),
                            DataCell(
                              Text(
                                iface.displayAddress,
                                style: const TextStyle(fontFamily: 'Consolas'),
                              ),
                            ),
                            DataCell(
                              Text(
                                iface.hasGateway ? iface.gateway! : '—',
                                style: const TextStyle(fontFamily: 'Consolas'),
                              ),
                            ),
                            DataCell(Text(iface.status)),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _WindowsRoutesPanel extends StatelessWidget {
  final List<ActiveRoute> routes;
  final List<NetworkInterface> interfaces;
  final bool onlyHostRoutes;
  final ValueChanged<bool> onToggleHostOnly;

  const _WindowsRoutesPanel({
    required this.routes,
    required this.interfaces,
    required this.onlyHostRoutes,
    required this.onToggleHostOnly,
  });

  String _interfaceLabel(int index) {
    for (final iface in interfaces) {
      if (iface.index == index) return '${iface.name} (IF $index)';
    }
    return 'IF $index';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final filtered = onlyHostRoutes
        ? routes.where((r) => r.isHostRoute).toList()
        : routes;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.list_alt_rounded, size: 20),
        title: Text(
          'Tabela de rotas IPv4 do Windows (${routes.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          'Rotas ativas consultadas diretamente do sistema operacional',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('Apenas rotas /32'),
                  selected: onlyHostRoutes,
                  onSelected: onToggleHostOnly,
                ),
                const SizedBox(width: 12),
                Text(
                  'Exibindo ${filtered.length} rota(s)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Nenhuma rota correspondente encontrada.'),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      columnSpacing: 24,
                      headingRowHeight: 38,
                      dataRowMinHeight: 40,
                      dataRowMaxHeight: 46,
                      columns: const [
                        DataColumn(label: Text('Destino')),
                        DataColumn(label: Text('Gateway / Next Hop')),
                        DataColumn(label: Text('Interface')),
                        DataColumn(label: Text('Métrica')),
                        DataColumn(label: Text('Tipo')),
                      ],
                      rows: filtered.map((route) {
                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                route.destinationPrefix,
                                style: const TextStyle(fontFamily: 'Consolas'),
                              ),
                            ),
                            DataCell(
                              Text(
                                route.nextHop == '0.0.0.0'
                                    ? 'On-link (0.0.0.0)'
                                    : route.nextHop,
                                style: const TextStyle(fontFamily: 'Consolas'),
                              ),
                            ),
                            DataCell(
                              Text(_interfaceLabel(route.interfaceIndex)),
                            ),
                            DataCell(Text('${route.metric}')),
                            DataCell(
                              Text(
                                route.isPersistent
                                    ? 'Persistente'
                                    : 'Temporária',
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
