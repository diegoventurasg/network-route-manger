import 'package:flutter/material.dart';

import '../models/network_interface.dart';
import '../models/route_entry.dart';
import '../services/route_service.dart';

/// Compact dialog form for creating or editing a route association.
class RouteFormDialog extends StatefulWidget {
  final List<NetworkInterface> interfaces;
  final RouteEntry? initialEntry;

  const RouteFormDialog({
    super.key,
    required this.interfaces,
    this.initialEntry,
  });

  bool get isEditing => initialEntry != null;

  @override
  State<RouteFormDialog> createState() => _RouteFormDialogState();
}

class _RouteFormDialogState extends State<RouteFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _descriptionController;
  late final TextEditingController _ipController;
  late final TextEditingController _gatewayController;

  int? _selectedInterfaceIndex;
  late RouteType _routeType;
  bool _missingSavedInterface = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEntry;

    _descriptionController = TextEditingController(
      text: initial?.description ?? '',
    );
    _ipController = TextEditingController(text: initial?.destinationIp ?? '');
    _routeType = initial?.routeType ?? RouteType.temporary;

    if (widget.interfaces.isNotEmpty) {
      if (initial != null) {
        final found = widget.interfaces.any(
          (i) => i.index == initial.interfaceIndex,
        );
        if (found) {
          _selectedInterfaceIndex = initial.interfaceIndex;
        } else {
          _missingSavedInterface = true;
          _selectedInterfaceIndex = widget.interfaces.first.index;
        }
      } else {
        final preferred = widget.interfaces.firstWhere(
          (i) => i.isUp,
          orElse: () => widget.interfaces.first,
        );
        _selectedInterfaceIndex = preferred.index;
      }
    }

    final selected = _selectedInterface;
    final initialGateway = initial != null
        ? (initial.usesDirectInterface ? '' : initial.gateway)
        : (selected?.gateway ?? '');
    _gatewayController = TextEditingController(text: initialGateway);
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _ipController.dispose();
    _gatewayController.dispose();
    super.dispose();
  }

  NetworkInterface? get _selectedInterface {
    if (_selectedInterfaceIndex == null) return null;
    for (final iface in widget.interfaces) {
      if (iface.index == _selectedInterfaceIndex) return iface;
    }
    return null;
  }

  void _onInterfaceChanged(int? newIndex) {
    if (newIndex == null) return;
    setState(() {
      _selectedInterfaceIndex = newIndex;
      _missingSavedInterface = false;
      _gatewayController.text = _selectedInterface?.gateway ?? '';
    });
  }

  String? _resolvedEffectiveGateway() {
    final iface = _selectedInterface;
    if (iface == null) return null;
    final ip = _ipController.text.trim();
    if (RouteService.validateIpv4(ip) != null) {
      final gw = _gatewayController.text.trim();
      return gw.isEmpty ? '0.0.0.0' : gw;
    }
    return RouteService.resolveEffectiveGateway(
      destinationIp: ip,
      interface: iface,
      customGateway: _gatewayController.text.trim(),
    );
  }

  bool _isOnLocalSubnet() {
    final iface = _selectedInterface;
    if (iface == null ||
        iface.ipv4Address == null ||
        iface.prefixLength == null) {
      return false;
    }
    final ip = _ipController.text.trim();
    if (RouteService.validateIpv4(ip) != null) return false;
    return RouteService.isIpInSubnet(
      ip,
      iface.ipv4Address!,
      iface.prefixLength!,
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final iface = _selectedInterface;
    if (iface == null) return;

    final destinationIp = _ipController.text.trim();
    final effectiveGateway = RouteService.resolveEffectiveGateway(
      destinationIp: destinationIp,
      interface: iface,
      customGateway: _gatewayController.text.trim(),
    );

    final entry = RouteEntry(
      id:
          widget.initialEntry?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      description: _descriptionController.text.trim(),
      destinationIp: destinationIp,
      interfaceName: iface.name,
      interfaceIndex: iface.index,
      gateway: effectiveGateway,
      routeType: _routeType,
    );

    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final iface = _selectedInterface;
    final effectiveGateway = _resolvedEffectiveGateway();
    final isOnLink = _isOnLocalSubnet();

    return AlertDialog(
      title: Text(widget.isEditing ? 'Editar associação' : 'Nova associação'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.interfaces.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Nenhuma interface de rede disponível.',
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                if (_missingSavedInterface && widget.initialEntry != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.errorContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'A interface original "${widget.initialEntry!.interfaceName}" '
                      '(IF ${widget.initialEntry!.interfaceIndex}) não foi encontrada. '
                      'Selecione uma interface ativa.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                TextFormField(
                  controller: _descriptionController,
                  decoration: const InputDecoration(
                    labelText: 'Descrição',
                    hintText: 'Ex: Servidor ERP, Banco local',
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Informe uma descrição para identificar o sistema.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _ipController,
                  decoration: const InputDecoration(
                    labelText: 'IP de destino (IPv4)',
                    hintText: 'Ex: 192.168.20.50',
                    helperText: 'Máscara padrão /32 (255.255.255.255)',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (value) => RouteService.validateIpv4(value ?? ''),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _selectedInterfaceIndex,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Interface de rede',
                  ),
                  items: widget.interfaces.map((item) {
                    return DropdownMenuItem<int>(
                      value: item.index,
                      child: Row(
                        children: [
                          Icon(
                            item.isUp ? Icons.circle : Icons.circle_outlined,
                            size: 10,
                            color: item.isUp
                                ? Colors.green.shade600
                                : colors.outline,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${item.name} (IF ${item.index}) — ${item.status}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: _onInterfaceChanged,
                  validator: (value) {
                    if (value == null) {
                      return 'Selecione uma interface de rede.';
                    }
                    return null;
                  },
                ),
                if (iface != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest.withValues(
                        alpha: 0.45,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Informações da interface selecionada',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _InterfaceInfoRow(label: 'Nome', value: iface.name),
                        _InterfaceInfoRow(
                          label: 'Endereço IPv4',
                          value: iface.displayAddress,
                        ),
                        _InterfaceInfoRow(
                          label: 'Gateway padrão',
                          value: iface.hasGateway
                              ? iface.gateway!
                              : 'Sem gateway (direto)',
                        ),
                        _InterfaceInfoRow(
                          label: 'Índice (IF)',
                          value: '${iface.index}',
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _gatewayController,
                  decoration: const InputDecoration(
                    labelText: 'Gateway',
                    hintText: 'Vazio ou 0.0.0.0 para associação direta',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (value) {
                    final trimmed = (value ?? '').trim();
                    if (trimmed.isEmpty) return null;
                    return RouteService.validateIpv4(trimmed, allowZero: true);
                  },
                ),
                if (iface != null && effectiveGateway != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    effectiveGateway == '0.0.0.0'
                        ? (isOnLink
                              ? 'Topologia: IP na mesma sub-rede da interface — será usada associação direta (0.0.0.0 IF ${iface.index}).'
                              : 'Topologia: Sem gateway — será usada associação direta (0.0.0.0 IF ${iface.index}).')
                        : 'Topologia: Destino externo — será usado gateway $effectiveGateway (IF ${iface.index}).',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text('Tipo de rota', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                SegmentedButton<RouteType>(
                  segments: const [
                    ButtonSegment<RouteType>(
                      value: RouteType.temporary,
                      label: Text('Temporária'),
                      icon: Icon(Icons.timer_outlined, size: 18),
                    ),
                    ButtonSegment<RouteType>(
                      value: RouteType.persistent,
                      label: Text('Persistente'),
                      icon: Icon(Icons.push_pin_outlined, size: 18),
                    ),
                  ],
                  selected: {_routeType},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _routeType = selection.first;
                    });
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: widget.interfaces.isEmpty ? null : _submit,
          child: Text(widget.isEditing ? 'Salvar' : 'Cadastrar'),
        ),
      ],
    );
  }
}

class _InterfaceInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InterfaceInfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
