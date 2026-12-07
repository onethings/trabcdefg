import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:trabcdefg/providers/traccar_provider.dart';
import 'package:trabcdefg/src/generated_api/api.dart' as api;
import 'package:trabcdefg/src/utils/app_clock.dart';
import 'package:trabcdefg/src/utils/status_utils.dart';

import '../notifications_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(color: (isDark ? Colors.black : Colors.white).withValues(alpha: 0.1)),
          ),
        ),
        title: Text('dashboardTitle'.tr, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.5)),
        actions: [IconButton(icon: const Icon(Icons.notifications_none_rounded), onPressed: () => Get.to(() => const NotificationsScreen()))],
      ),
      body: Stack(
        children: [
          _buildBackground(theme),
          SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                final TraccarProvider provider = context.read<TraccarProvider>();
                await provider.fetchInitialData();
                await provider.fetchTodayMileage();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                // The minute tick keeps "offline" honest for a device that
                // stopped reporting; the Selector keeps position packets out.
                child: ValueListenableBuilder<DateTime>(
                  valueListenable: AppClock.instance.minutes,
                  builder: (context, _, _) => Selector<TraccarProvider, _DashboardView>(
                    selector: (_, provider) => _DashboardView.of(provider),
                    builder: (context, view, _) => _buildBody(context, view, theme),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, _DashboardView view, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildGreeting(view, theme),
        const SizedBox(height: 24),
        _buildStatusSection(context, view.online, view.moving, view.offline, view.total),
        const SizedBox(height: 24),
        _buildSummaryCard(context, 'dashboardTodayDistance'.tr, view.distanceLabel, Icons.auto_graph_rounded, theme.colorScheme.primary),
        const SizedBox(height: 24),
        Text('sharedAlarms'.tr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        _buildAlarmList(context, view),
      ],
    );
  }

  Widget _buildBackground(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [theme.colorScheme.primary.withValues(alpha: 0.08), theme.colorScheme.surface, theme.colorScheme.secondary.withValues(alpha: 0.05)]),
      ),
    );
  }

  Widget _buildGreeting(_DashboardView view, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${'dashboardHello'.tr}, ${view.greetingName} 👋', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -1)),
        Text('dashboardWelcomeBack'.tr, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _buildStatusSection(BuildContext context, int online, int moving, int offline, int total) {
    return Row(
      children: [
        Expanded(child: _buildSmallStatusCard(context, 'dashboardOnline'.tr, online.toString(), Colors.green)),
        const SizedBox(width: 12),
        Expanded(child: _buildSmallStatusCard(context, 'dashboardMoving'.tr, moving.toString(), Colors.blue)),
        const SizedBox(width: 12),
        Expanded(child: _buildSmallStatusCard(context, 'dashboardOffline'.tr, offline.toString(), Colors.grey)),
      ],
    );
  }

  Widget _buildSmallStatusCard(BuildContext context, String title, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black).withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2), width: 1.5),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context, String title, String value, IconData icon, Color color) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color.withValues(alpha: 0.8), color], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 15, offset: const Offset(0, 8))],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
          const SizedBox(width: 20),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: Colors.white70, fontSize: 14)),
              Text(
                value,
                style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAlarmList(BuildContext context, _DashboardView view) {
    if (view.alarms.isEmpty) {
      return Container(
        height: 100,
        alignment: Alignment.center,
        child: Text('dashboardNoEvents'.tr, style: const TextStyle(color: Colors.grey)),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: view.alarms.length,
      itemBuilder: (context, index) {
        final _AlarmRow alarm = view.alarms[index];
        final String timeAgo = alarm.eventTime != null ? _formatTimeAgo(alarm.eventTime!) : '—';

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.withValues(alpha: 0.1)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.error.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                child: Icon(_getAlarmIcon(alarm.type), size: 20, color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      alarm.deviceName,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (alarm.geofenceName != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(Icons.flag_rounded, size: 11, color: Theme.of(context).colorScheme.secondary),
                          const SizedBox(width: 3),
                          Text(
                            alarm.geofenceName!,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Theme.of(context).colorScheme.secondary),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      (alarm.type ?? 'unknownEvent').tr,
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(timeAgo, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, size: 18, color: Colors.grey),
            ],
          ),
        );
      },
    );
  }

  IconData _getAlarmIcon(String? type) {
    switch (type) {
      case 'deviceOnline':
        return Icons.cloud_done_rounded;
      case 'deviceOffline':
        return Icons.cloud_off_rounded;
      case 'deviceMoving':
        return CupertinoIcons.car_fill;
      case 'deviceStopped':
        return Icons.stop_circle_rounded;
      case 'geofenceEnter':
        return Icons.login_rounded;
      case 'geofenceExit':
        return Icons.logout_rounded;
      case 'alarm':
        return Icons.warning_amber_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  String _formatTimeAgo(DateTime dateTime) {
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    if (diff.inMinutes < 1) {
      return 'justNow'.tr;
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h';
    } else {
      return DateFormat.MMMd().add_jm().format(dateTime);
    }
  }
}

/// Everything the dashboard shows, derived from the provider in one pass. The
/// Selector compares this, so a position packet that moves nothing on the
/// dashboard does not rebuild it.
class _DashboardView {
  const _DashboardView({
    required this.greetingName,
    required this.online,
    required this.moving,
    required this.offline,
    required this.total,
    required this.distanceLabel,
    required this.alarms,
  });

  final String greetingName;
  final int online;
  final int moving;
  final int offline;
  final int total;
  final String distanceLabel;
  final List<_AlarmRow> alarms;

  factory _DashboardView.of(TraccarProvider provider) {
    final DateTime now = DateTime.now().toUtc();
    int online = 0;
    int offline = 0;
    for (final api.Device device in provider.devices) {
      final api.Position? position = device.id == null ? null : provider.getPosition(device.id!);
      switch (resolveDeviceStatus(device, position, now)) {
        case 'online':
          online++;
        case 'offline':
          offline++;
        default:
          break;
      }
    }
    final int moving = provider.positions.where((p) => (p.speed ?? 0.0) > 1.0).length;

    // 今日里程來自 /reports/summary；positions 的 totalDistance 是累計里程，不能拿來當今日
    final double totalKm = provider.todayMileageKm.values.fold(0, (sum, km) => sum + km);
    final String distanceLabel = provider.isLoadingTodayMileage && provider.todayMileageKm.isEmpty ? '—' : '${totalKm.toStringAsFixed(1)} ${'sharedKm'.tr}';

    final List<_AlarmRow> alarms = <_AlarmRow>[];
    for (final MapEntry<int, api.Event> entry in provider.latestDeviceEvent.entries) {
      final api.Event event = entry.value;
      final api.Device? device = provider.devices.cast<api.Device?>().firstWhere((d) => d?.id == entry.key, orElse: () => null);
      alarms.add(
        _AlarmRow(
          deviceId: entry.key,
          deviceName: device?.name ?? '—',
          geofenceName: provider.getGeofenceName(event.geofenceId),
          type: event.type,
          eventTime: event.eventTime,
        ),
      );
    }

    return _DashboardView(
      greetingName: provider.currentUser?.name ?? 'Admin',
      online: online,
      moving: moving,
      offline: offline,
      total: provider.devices.length,
      distanceLabel: distanceLabel,
      alarms: alarms,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _DashboardView &&
      other.greetingName == greetingName &&
      other.online == online &&
      other.moving == moving &&
      other.offline == offline &&
      other.total == total &&
      other.distanceLabel == distanceLabel &&
      listEquals(other.alarms, alarms);

  @override
  int get hashCode => Object.hash(greetingName, online, moving, offline, total, distanceLabel, Object.hashAllUnordered(alarms));
}

/// One row in the dashboard's alarm list.
class _AlarmRow {
  const _AlarmRow({required this.deviceId, required this.deviceName, required this.geofenceName, required this.type, required this.eventTime});

  final int deviceId;
  final String deviceName;
  final String? geofenceName;
  final String? type;
  final DateTime? eventTime;

  @override
  bool operator ==(Object other) =>
      other is _AlarmRow &&
      other.deviceId == deviceId &&
      other.deviceName == deviceName &&
      other.geofenceName == geofenceName &&
      other.type == type &&
      other.eventTime == eventTime;

  @override
  int get hashCode => Object.hash(deviceId, deviceName, geofenceName, type, eventTime);
}
