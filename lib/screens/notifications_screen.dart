import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:trabcdefg/providers/traccar_provider.dart';
import 'package:trabcdefg/services/notification_settings_service.dart';
import 'package:trabcdefg/src/generated_api/api.dart' as api;
import 'package:trabcdefg/src/utils/event_labels.dart';

import 'notification_settings_screen.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _timerDurationSec = 300;
  Map<int, int> _colorThresholds = {
    5: 0xFFFF1744, // Red
    4: 0xFFFF9100, // Orange
    3: 0xFFFFEA00, // Yellow
    2: 0xFF2979FF, // Blue
    1: 0xFF00E676, // Green
  };
  List<String> _cardFieldsOrder = [];
  List<String> _visibleFields = [];

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final duration = await NotificationSettingsService.getTimerDuration();
    final colors = await NotificationSettingsService.getAllColorThresholds();
    final order = await NotificationSettingsService.getCardFieldsOrder();
    final visible = await NotificationSettingsService.getVisibleCardFields();
    if (mounted) {
      setState(() {
        _timerDurationSec = duration;
        _colorThresholds = colors;
        _cardFieldsOrder = order;
        _visibleFields = visible;
      });
    }
  }

  Future<void> _openSettings() async {
    await Get.to(() => const NotificationSettingsScreen());
    // Reload settings after returning
    await _loadSettings();
  }

  /// Returns true if the event type is configured on the server (or no server config = show all).
  /// [serverTypes] is built once per build, not once per event.
  bool _isEventVisible(api.Event event, Set<String> serverTypes) {
    if (serverTypes.isEmpty) return true; // no server config = show all
    return serverTypes.contains(event.type);
  }

  void _showHelpDialog(BuildContext context) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => Container(
        height: 500,
        padding: const EdgeInsets.symmetric(vertical: 12),
        color: Theme.of(ctx).colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.info_circle,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'notificationsHowToTitle'.tr,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _helpSection(
                        'notificationsHelpCountdownTitle'.tr,
                        'notificationsHelpCountdownBody'.tr,
                      ),
                      const SizedBox(height: 16),
                      _helpSection(
                        'notificationsTimerColors'.tr,
                        'notificationsHelpColorsBody'.tr,
                      ),
                      const SizedBox(height: 16),
                      _helpSection(
                        'notificationsHelpFilterTitle'.tr,
                        'notificationsHelpFilterBody'.tr,
                      ),
                      const SizedBox(height: 16),
                      _helpSection(
                        'notificationsCardLayout'.tr,
                        'notificationsHelpCardBody'.tr,
                      ),
                      const SizedBox(height: 16),
                      _helpSection(
                        'notificationsHelpGeofenceTitle'.tr,
                        'notificationsHelpGeofenceBody'.tr,
                      ),
                    ],
                  ),
                ),
              ),
              CupertinoButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'sharedAccept'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _helpSection(String title, String body) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(body, style: const TextStyle(fontSize: 13, height: 1.4)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          'notificationsTitle'.tr,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              color: (isDark ? Colors.black : Colors.white).withValues(
                alpha: 0.1,
              ),
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(CupertinoIcons.info_circle),
            tooltip: 'notificationsHowToTitle'.tr,
            onPressed: () => _showHelpDialog(context),
          ),
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            tooltip: 'notificationsSettingsTitle'.tr,
            onPressed: _openSettings,
          ),
        ],
      ),
      body: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.colorScheme.primary.withValues(alpha: 0.08),
                  theme.colorScheme.surface,
                  theme.colorScheme.secondary.withValues(alpha: 0.05),
                ],
              ),
            ),
          ),
          SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                await context.read<TraccarProvider>().fetchInitialData();
              },
              // Only the event list, the device names it shows and the server
              // filter rebuild this page. Position packets no longer do.
              child: Selector<TraccarProvider, _EventsSignature>(
                selector: (_, provider) => _EventsSignature.of(provider),
                builder: (context, _, _) => _buildEventList(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEventList(BuildContext context) {
    final provider = context.read<TraccarProvider>();

    // getServerEventTypes() allocates a Set, so build it once here instead of
    // inside the predicate where it ran per event.
    final Set<String> serverEventTypes = provider.getServerEventTypes();
    final displayedEvents = provider.events.where((e) => _isEventVisible(e, serverEventTypes)).toList();

    if (displayedEvents.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.notifications_none_rounded,
                size: 64,
                color: Colors.grey.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 16),
              Text(
                'dashboardNoEvents'.tr,
                style: const TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ],
      );
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      itemCount: displayedEvents.length,
      itemBuilder: (context, index) {
        // Show latest events first
        final event = displayedEvents[displayedEvents.length - 1 - index];
        final api.Device? device = event.deviceId == null
            ? null
            : provider.devices.cast<api.Device?>().firstWhere(
                (d) => d?.id == event.deviceId,
                orElse: () => null,
              );
        return _EventCard(
          event: event,
          deviceName: device?.name,
          geofenceName: provider.getGeofenceName(event.geofenceId),
          timerDurationSec: _timerDurationSec,
          colorThresholds: _colorThresholds,
          cardFieldsOrder: _cardFieldsOrder,
          visibleFields: _visibleFields,
        );
      },
    );
  }
}

/// What the event page depends on besides positions. Identity of the newest
/// event plus the device/geofence/filter sets covers everything a card reads.
class _EventsSignature {
  const _EventsSignature(this.hash);

  final int hash;

  factory _EventsSignature.of(TraccarProvider provider) {
    final List<api.Event> events = provider.events;
    return _EventsSignature(
      Object.hash(
        events.length,
        events.isEmpty ? 0 : events.last.id,
        provider.devicesRevision,
        Object.hashAllUnordered(provider.geofences.map((g) => '${g.id}:${g.name}')),
        Object.hashAllUnordered(provider.serverNotifications.map((n) => n.type)),
      ),
    );
  }

  @override
  bool operator ==(Object other) => other is _EventsSignature && other.hash == hash;

  @override
  int get hashCode => hash;
}

// ---------------------------------------------------------------------------
// Event card widget
// ---------------------------------------------------------------------------
class _EventCard extends StatefulWidget {
  final api.Event event;
  final String? deviceName;
  final String? geofenceName;
  final int timerDurationSec;
  final Map<int, int> colorThresholds;
  final List<String> cardFieldsOrder;
  final List<String> visibleFields;

  const _EventCard({
    required this.event,
    required this.deviceName,
    required this.geofenceName,
    required this.timerDurationSec,
    required this.colorThresholds,
    required this.cardFieldsOrder,
    required this.visibleFields,
  });

  @override
  State<_EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<_EventCard> {
  int _remainingSecs = 0;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _remainingSecs = _computeRemainingSecs();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _EventCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timerDurationSec != widget.timerDurationSec ||
        oldWidget.event.eventTime != widget.event.eventTime) {
      _remainingSecs = _computeRemainingSecs();
      _syncTimer();
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  /// Remaining seconds from event.eventTime + the configured timer duration.
  int _computeRemainingSecs() {
    final eventTime = widget.event.eventTime;
    if (eventTime == null) return 0;
    final deadline = eventTime.add(Duration(seconds: widget.timerDurationSec));
    return deadline.difference(DateTime.now()).inSeconds;
  }

  /// Countdown ticks this card only. No timer when the event has no time
  /// or the countdown already expired.
  void _syncTimer() {
    _tickTimer?.cancel();
    _tickTimer = null;
    if (widget.event.eventTime == null || _remainingSecs <= 0) return;
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final remaining = _computeRemainingSecs();
      setState(() => _remainingSecs = remaining);
      if (remaining <= 0) {
        _tickTimer?.cancel();
        _tickTimer = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final event = widget.event;
    final remainingSecs = _remainingSecs;
    final timerColor = _timerColorFor(remainingSecs, widget.colorThresholds);

    final deviceName = widget.deviceName;
    final geofenceName = widget.geofenceName;
    final eventType = eventTypeLabel(event.type);
    final timeStr = DateFormat.yMMMd().add_jm().format(
      event.eventTime?.toLocal() ?? DateTime.now(),
    );

    final hasTimer = event.eventTime != null;
    final isExpired = remainingSecs <= 0;

    // Compute visible fields: respect both order and visibility toggle
    final shownFields = widget.cardFieldsOrder
        .where(
          (f) =>
              widget.visibleFields.contains(f) &&
              _fieldAvailable(f, deviceName, geofenceName),
        )
        .toList();
    final fieldCount = shownFields.length;

    // Dynamic sizing
    double titleSize; // for event type
    double bodySize; // for device, geofence, time
    double iconSize;
    double spacing;
    if (fieldCount <= 1) {
      titleSize = 20;
      bodySize = 18;
      iconSize = 32;
      spacing = 6;
    } else if (fieldCount == 2) {
      titleSize = 17;
      bodySize = 15;
      iconSize = 28;
      spacing = 4;
    } else {
      titleSize = 15;
      bodySize = 13;
      iconSize = 24;
      spacing = 3;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: hasTimer && !isExpired
              ? Color(timerColor).withValues(alpha: 0.3)
              : Colors.grey.withValues(alpha: 0.1),
          width: hasTimer && !isExpired ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        crossAxisAlignment: fieldCount <= 1
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          // Icon
          Container(
            padding: EdgeInsets.all(iconSize > 24 ? 14 : 12),
            decoration: BoxDecoration(
              color: hasTimer && !isExpired
                  ? Color(timerColor).withValues(alpha: 0.15)
                  : theme.colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              _getEventIcon(event.type),
              size: iconSize,
              color: hasTimer && !isExpired
                  ? Color(timerColor)
                  : theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 16),
          // Content — built dynamically from cardFields order
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final field in shownFields) ...[
                  if (shownFields.indexOf(field) > 0) SizedBox(height: spacing),
                  _buildField(
                    field,
                    eventType,
                    deviceName,
                    geofenceName,
                    timeStr,
                    titleSize,
                    bodySize,
                    theme,
                  ),
                ],
              ],
            ),
          ),
          // Timer
          if (hasTimer) ...[
            const SizedBox(width: 12),
            _buildTimerBadge(context),
          ],
        ],
      ),
    );
  }

  bool _fieldAvailable(String field, String? deviceName, String? geofenceName) {
    switch (field) {
      case 'deviceName':
        return deviceName != null;
      case 'geofenceName':
        return geofenceName != null;
      case 'type':
      case 'time':
        return true;
      default:
        return false;
    }
  }

  Widget _buildField(
    String field,
    String eventType,
    String? deviceName,
    String? geofenceName,
    String timeStr,
    double titleSize,
    double bodySize,
    ThemeData theme,
  ) {
    switch (field) {
      case 'type':
        return Text(
          eventType,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: titleSize,
            letterSpacing: -0.3,
          ),
        );
      case 'deviceName':
        return Text(
          deviceName!,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: bodySize,
            color: theme.colorScheme.primary,
          ),
        );
      case 'geofenceName':
        return Row(
          children: [
            Icon(
              Icons.flag_rounded,
              size: bodySize - 2,
              color: theme.colorScheme.secondary,
            ),
            const SizedBox(width: 4),
            Text(
              geofenceName!,
              style: TextStyle(
                fontSize: bodySize,
                fontWeight: FontWeight.w500,
                color: theme.colorScheme.secondary,
              ),
            ),
          ],
        );
      case 'time':
        return Text(
          timeStr,
          style: TextStyle(
            fontSize: bodySize,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildTimerBadge(BuildContext context) {
    final color = Color(_timerColorFor(_remainingSecs, widget.colorThresholds));
    final isExpired = _remainingSecs <= 0;
    final timeStr = NotificationSettingsService.formatDuration(
      Duration(seconds: _remainingSecs < 0 ? 0 : _remainingSecs),
    );

    return Container(
      constraints: const BoxConstraints(minWidth: 68),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isExpired ? 0.1 : 0.2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isExpired ? Icons.timer_off_rounded : Icons.timer_outlined,
            size: 16,
            color: isExpired ? Colors.grey : color,
          ),
          const SizedBox(height: 2),
          Text(
            timeStr,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: isExpired ? Colors.grey : color,
            ),
          ),
        ],
      ),
    );
  }

  IconData _getEventIcon(String? type) {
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
        return Icons.event_note_rounded;
    }
  }
}

/// Color for a given remaining seconds, based on the configured thresholds.
int _timerColorFor(int remainingSecs, Map<int, int> thresholds) {
  if (remainingSecs <= 0) return 0xFF9E9E9E; // grey when expired
  if (thresholds.isEmpty) return 0xFF9E9E9E;
  final remainingMinutes = (remainingSecs / 60).ceil();
  final sorted = thresholds.keys.toList()..sort((a, b) => b.compareTo(a));
  for (final min in sorted) {
    if (remainingMinutes >= min) {
      return thresholds[min]!;
    }
  }
  return thresholds.values.last;
}
