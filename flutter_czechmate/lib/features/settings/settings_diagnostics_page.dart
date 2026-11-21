import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/board_timer_state.dart';
import '../../core/services/ble_czechmate_client.dart';
import '../../l10n/app_localizations.dart';
import '../connection/board_session_notifier.dart';
import '../connection/connection_orchestrator.dart';
import 'board_device_features_view.dart';
import 'developer_settings_view.dart';

/// §3.4 — link quality from the ESP32-C6 (BLE network char and `/api/wifi/status`).
class SettingsDiagnosticsPage extends ConsumerStatefulWidget {
  /// Creates a `SettingsDiagnosticsPage`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const SettingsDiagnosticsPage({super.key});

  /// Creates the mutable state paired with this widget.
  ///
  /// Returns `ConsumerState<SettingsDiagnosticsPage>`.
  @override
  ConsumerState<SettingsDiagnosticsPage> createState() =>
      _SettingsDiagnosticsPageState();
}

class _SettingsDiagnosticsPageState
    extends ConsumerState<SettingsDiagnosticsPage> {
  EspWifiStatus? _lan;
  EspWifiStatus? _ble;
  bool _loading = true;
  Timer? _tick;
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _tick = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_load(quiet: true));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    final gen = ++_loadGen;
    if (!quiet && mounted) setState(() => _loading = true);
    final session = ref.read(boardSessionNotifierProvider);
    EspWifiStatus? lan;
    EspWifiStatus? ble;
    try {
      lan = await ref
          .read(boardSessionNotifierProvider.notifier)
          .fetchBoardWifiStatus();
    } catch (_) {}
    if (session.bleGattConnected) {
      ble = await _readBleNetwork();
    }
    if (!mounted || gen != _loadGen) return;
    setState(() {
      _lan = lan;
      _ble = ble;
      _loading = false;
    });
  }

  Future<EspWifiStatus?> _readBleNetwork() async {
    try {
      for (final device in FlutterBluePlus.connectedDevices) {
        final services = device.servicesList.isNotEmpty
            ? device.servicesList
            : await device.discoverServices();
        for (final service in services) {
          if (!_sameUuid(service.uuid, czechmateServiceGuid)) continue;
          for (final characteristic in service.characteristics) {
            if (!_sameUuid(characteristic.uuid, networkCharacteristicGuid)) {
              continue;
            }
            final raw = await characteristic.read();
            final status = _statusFromNetworkBytes(raw);
            if (status != null) return status;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plane =
        ref.watch(boardSessionNotifierProvider.notifier).transportPlane;
    final devMode = ref.watch(prefsRepositoryProvider).developerModeUnlocked;
    final dash = l10n.transportShortDash;
    final wifi = _pick(_lan?.staRssi, _ble?.staRssi, preferBle: false);
    final bleRssi = _pick(_lan?.bleRssi, _ble?.bleRssi, preferBle: true);
    final interval =
        _pick(_lan?.bleIntervalMs, _ble?.bleIntervalMs, preferBle: true);
    final bleDrops = _pick(_lan?.bleDrops, _ble?.bleDrops, preferBle: true);
    final wsDrops = _pick(_lan?.wsDrops, _ble?.wsDrops, preferBle: false);
    final free = _pick(_lan?.freeHeap, _ble?.freeHeap, preferBle: false);
    final minHeap =
        _pick(_lan?.minFreeHeap, _ble?.minFreeHeap, preferBle: false);
    final tabular = theme.textTheme.titleMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      fontWeight: FontWeight.w600,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsLinkDiagTitle),
        actions: [
          IconButton(
            tooltip: l10n.haMqttRefreshFromBoard,
            onPressed: _loading ? null : () => _load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            l10n.settingsLinkDiagLead,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _sourceLine(l10n),
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Material(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _MetricRow(
                  label: l10n.settingsLinkDiagWifiRssi,
                  value: _unit(wifi.value, l10n.settingsLinkDiagUnitDbm, dash),
                  valueStyle: tabular?.copyWith(color: _rssiColor(cs, wifi.value)),
                  chip: _chip(l10n, wifi.fromBle),
                  leading: Icon(
                    Icons.wifi_rounded,
                    color: _rssiColor(cs, wifi.value),
                  ),
                ),
                const Divider(height: 1, indent: 56),
                _MetricRow(
                  label: l10n.settingsLinkDiagBleRssi,
                  value:
                      _unit(bleRssi.value, l10n.settingsLinkDiagUnitDbm, dash),
                  valueStyle:
                      tabular?.copyWith(color: _rssiColor(cs, bleRssi.value)),
                  chip: _chip(l10n, bleRssi.fromBle),
                  leading: Icon(
                    Icons.bluetooth_rounded,
                    color: _rssiColor(cs, bleRssi.value),
                  ),
                ),
                const Divider(height: 1, indent: 56),
                _MetricRow(
                  label: l10n.settingsLinkDiagPlane,
                  value: _planeLabel(l10n, plane),
                  valueStyle: tabular,
                ),
                const Divider(height: 1, indent: 56),
                _MetricRow(
                  label: l10n.settingsLinkDiagBleInterval,
                  value: _unit(
                    interval.value,
                    l10n.settingsLinkDiagUnitMs,
                    dash,
                  ),
                  valueStyle: tabular,
                  chip: _chip(l10n, interval.fromBle),
                ),
                const Divider(height: 1, indent: 56),
                _MetricRow(
                  label: l10n.settingsLinkDiagDrops,
                  value: bleDrops.value == null && wsDrops.value == null
                      ? dash
                      : 'BLE ${bleDrops.value ?? dash} · WS ${wsDrops.value ?? dash}',
                  valueStyle: tabular,
                  chip: _chip(l10n, bleDrops.fromBle ?? wsDrops.fromBle),
                ),
                const Divider(height: 1, indent: 56),
                _MetricRow(
                  label: l10n.settingsLinkDiagHeap,
                  value: _kib(free.value, l10n.settingsLinkDiagUnitKib, dash),
                  valueStyle: tabular,
                  chip: _chip(l10n, free.fromBle),
                ),
                const Divider(height: 1, indent: 56),
                _MetricRow(
                  label: l10n.settingsLinkDiagMinHeap,
                  value:
                      _kib(minHeap.value, l10n.settingsLinkDiagUnitKib, dash),
                  valueStyle: tabular,
                  chip: _chip(l10n, minHeap.fromBle),
                ),
              ],
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
          if (devMode) ...[
            const SizedBox(height: 24),
            Material(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.memory_outlined),
                    title: Text(l10n.settingsNavBoardNvs),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const BoardDeviceFeaturesView(),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Icons.bug_report_outlined, color: cs.tertiary),
                    title: Text(l10n.settingsNavDeveloperDiag),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const DeveloperSettingsView(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _sourceLine(AppLocalizations l10n) {
    final lan = _lan != null;
    final ble = _ble != null;
    if (lan && ble) return l10n.settingsLinkDiagSourceBoth;
    if (lan) return l10n.settingsLinkDiagSourceLan;
    if (ble) return l10n.settingsLinkDiagSourceBle;
    return l10n.settingsLinkDiagSourceNone;
  }

  String? _chip(AppLocalizations l10n, bool? fromBle) {
    if (fromBle == null) return null;
    return fromBle ? l10n.settingsLinkDiagChipBle : l10n.settingsLinkDiagChipLan;
  }
}

class _Reading {
  const _Reading(this.value, this.fromBle);
  final int? value;
  final bool? fromBle;
}

_Reading _pick(int? lan, int? ble, {required bool preferBle}) {
  if (preferBle) {
    if (ble != null) return _Reading(ble, true);
    if (lan != null) return _Reading(lan, false);
  } else {
    if (lan != null) return _Reading(lan, false);
    if (ble != null) return _Reading(ble, true);
  }
  return const _Reading(null, null);
}

String _unit(int? value, String unit, String dash) {
  if (value == null) return dash;
  return '$value $unit';
}

String _kib(int? bytes, String unit, String dash) {
  if (bytes == null) return dash;
  return '${bytes ~/ 1024} $unit';
}

Color _rssiColor(ColorScheme cs, int? rssi) {
  if (rssi == null) return cs.onSurfaceVariant;
  if (rssi >= -55) return cs.primary;
  if (rssi >= -70) return cs.tertiary;
  return cs.error;
}

String _planeLabel(AppLocalizations l10n, TransportPlane plane) {
  return switch (plane) {
    TransportPlane.disconnected => l10n.settingsLinkPlaneDisconnected,
    TransportPlane.bleConnecting => l10n.settingsLinkPlaneBleConnecting,
    TransportPlane.bleRealtime => l10n.settingsLinkPlaneBleRealtime,
    TransportPlane.lanProbing => l10n.settingsLinkPlaneLanProbing,
    TransportPlane.wifiData => l10n.settingsLinkPlaneWifiData,
    TransportPlane.wifiSilent => l10n.settingsLinkPlaneWifiSilent,
    TransportPlane.bleFallback => l10n.settingsLinkPlaneBleFallback,
  };
}

bool _sameUuid(Guid a, Guid b) =>
    a.toString().toLowerCase() == b.toString().toLowerCase();

EspWifiStatus? _statusFromNetworkBytes(List<int> raw) {
  if (raw.isEmpty) return null;
  try {
    final bytes = raw.length >= 4 && raw[0] == 0x43 && raw[1] == 0x4d
        ? raw.sublist(4)
        : raw;
    final parsed = jsonDecode(utf8.decode(bytes));
    if (parsed is Map<String, dynamic>) {
      return EspWifiStatus.fromJson(parsed);
    }
    if (parsed is Map) {
      return EspWifiStatus.fromJson(Map<String, dynamic>.from(parsed));
    }
  } catch (_) {}
  return null;
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
    this.valueStyle,
    this.chip,
    this.leading,
  });

  final String label;
  final String value;
  final TextStyle? valueStyle;
  final String? chip;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(label, style: theme.textTheme.bodyLarge),
          ),
          if (chip != null) ...[
            Text(
              chip!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Text(value, style: valueStyle ?? theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}
