import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../navigation_map/domain/nav_models.dart';
import '../../../navigation_map/presentation/controllers/navigation_controller.dart';
import '../../../navigation_map/presentation/widgets/oled_preview.dart';
import '../../domain/companion_device.dart';
import '../../domain/companion_state.dart';
import '../../domain/sentient_catalog.dart';
import '../../application/aria_experience_orchestrator.dart';
import '../controllers/companion_controller.dart';
import '../widgets/sentient_circular_preview.dart';
import '../widgets/voice_link_card.dart';

/// Dedicated Bluetooth Companion screen for pairing, monitoring, and configuring
/// the ESP32-C3 ARIA-Orbit OLED hardware companion.
class BluetoothCompanionScreen extends ConsumerStatefulWidget {
  const BluetoothCompanionScreen({super.key});

  @override
  ConsumerState<BluetoothCompanionScreen> createState() =>
      _BluetoothCompanionScreenState();
}

class _BluetoothCompanionScreenState
    extends ConsumerState<BluetoothCompanionScreen>
    with WidgetsBindingObserver {
  String? _lastExpressionSent;
  String? _sendingExpression;

  static const List<(String, String, IconData)> _quickExpressions = [
    ('HAPPY', 'Happy', Icons.sentiment_very_satisfied_rounded),
    ('CURIOUS', 'Curious', Icons.psychology_alt_rounded),
    ('WINK', 'Wink', Icons.sentiment_satisfied_alt_rounded),
    ('SLEEPY', 'Sleepy', Icons.bedtime_outlined),
    ('LOVE', 'Warm', Icons.favorite_outline_rounded),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      ref.read(companionControllerProvider.notifier).refreshState();
      ref
          .read(navigationControllerProvider.notifier)
          .refreshPermissionAndLocation();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(companionControllerProvider.notifier).refreshState();
      ref
          .read(navigationControllerProvider.notifier)
          .refreshPermissionAndLocation();
    }
  }

  /// Resolves real Bluetooth hardware/runtime state to the canonical state pills:
  /// `Unsupported`, `Permission Needed`, `Bluetooth Off`, `Searching`,
  /// `Connecting`, `Connected`, `Disconnected`, `Available`, `Error`.
  (String, StatusType) _resolveStatusBadge(CompanionState state) {
    if (!state.bluetoothSupported) {
      return ('Unsupported', StatusType.error);
    }
    if (!state.hasBluetoothPermissions) {
      return ('Permission Needed', StatusType.warning);
    }
    if (!state.bluetoothEnabled) {
      return ('Bluetooth Off', StatusType.warning);
    }
    return switch (state.connectionState) {
      CompanionConnectionState.connected => ('Connected', StatusType.success),
      CompanionConnectionState.connecting ||
      CompanionConnectionState.reconnecting => (
        'Connecting',
        StatusType.warning,
      ),
      CompanionConnectionState.scanning => ('Searching', StatusType.info),
      CompanionConnectionState.error => ('Error', StatusType.error),
      CompanionConnectionState.disconnected =>
        state.lastDeviceAddress != null
            ? ('Disconnected', StatusType.offline)
            : ('Available', StatusType.info),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(companionControllerProvider);
    final controller = ref.read(companionControllerProvider.notifier);
    final bool canUseBluetooth =
        state.bluetoothSupported &&
        state.bluetoothEnabled &&
        state.hasBluetoothPermissions;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bluetooth Companion'),
        actions: [
          AppIconButton(
            icon: Icons.hub_outlined,
            tooltip: 'Open ARIA Link',
            onPressed: () => context.push(AppConstants.routeAriaLink),
          ),
          AppIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh companion status',
            onPressed: controller.refreshState,
          ),
        ],
      ),
      body: AriaSafeContent(
        maxWidth: 760,
        child: !state.bluetoothSupported
            ? ListView(
                padding: const EdgeInsets.symmetric(vertical: AriaSpacing.lg),
                children: [
                  _buildConnectionOverviewCard(
                    context,
                    theme,
                    state,
                    controller,
                    canUseBluetooth: false,
                  ),
                  const SizedBox(height: AriaSpacing.lg),
                  const AppEmptyState(
                    icon: Icons.bluetooth_disabled_rounded,
                    title: 'Bluetooth Low Energy Unsupported',
                    subtitle:
                        'This device does not support Bluetooth Low Energy (BLE), which is required to pair with an ARIA-Orbit hardware companion. On-device AI chat and voice continue to work normally.',
                  ),
                ],
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: AriaSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildConnectionOverviewCard(
                      context,
                      theme,
                      state,
                      controller,
                      canUseBluetooth: canUseBluetooth,
                    ),
                    const SizedBox(height: AriaSpacing.lg),

                    if (state.connectionState ==
                            CompanionConnectionState.error &&
                        state.errorMessage != null) ...[
                      AppCard(
                        variant: AppCardVariant.outlined,
                        borderColor: context.ariaTokens.error.color.withValues(
                          alpha: 0.45,
                        ),
                        child: AppErrorState(
                          icon: Icons.bluetooth_disabled_rounded,
                          title: 'Connection Issue',
                          message: state.errorMessage!,
                          retryLabel: canUseBluetooth
                              ? 'Scan Again'
                              : 'Refresh Status',
                          onRetry: canUseBluetooth
                              ? controller.startScan
                              : controller.refreshState,
                          secondaryActionLabel:
                              state.lastDeviceAddress != null && canUseBluetooth
                              ? 'Reconnect Last Device'
                              : null,
                          onSecondaryAction:
                              state.lastDeviceAddress != null && canUseBluetooth
                              ? () => controller.connect(
                                  state.lastDeviceAddress!,
                                  name: state.lastDeviceName,
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                    ],

                    if (!state.hasBluetoothPermissions) ...[
                      AppPermissionRationaleCard(
                        icon: Icons.bluetooth_searching_rounded,
                        title: 'Bluetooth Permission Needed',
                        rationale:
                            'ARIA needs Nearby Devices / Bluetooth permission to scan for and connect to your ESP32-C3 ARIA-Orbit companion over BLE.',
                        privacyNote:
                            'Bluetooth access is used only to connect locally to your companion hardware. No location or scan data leaves your phone.',
                        status: PermissionCardStatus.notGranted,
                        grantLabel: 'Allow Bluetooth',
                        onRequestPermission:
                            controller.requestBluetoothPermissions,
                        secondaryLabel: 'App Info',
                        onSecondary: controller.openAppInfoSettings,
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                    ],

                    if (state.hasBluetoothPermissions &&
                        !state.bluetoothEnabled) ...[
                      AppPermissionRationaleCard(
                        icon: Icons.bluetooth_disabled_rounded,
                        title: 'Turn On Bluetooth',
                        rationale:
                            'Bluetooth is currently switched off on your phone. Enable Bluetooth to discover and synchronize with ARIA-Orbit.',
                        status: PermissionCardStatus.permanentlyDenied,
                        openSettingsLabel: 'Open Bluetooth Settings',
                        onOpenSettings: controller.openBluetoothSettings,
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                    ],

                    if (state.mediaSyncAvailable &&
                        !state.hasNotificationAccess) ...[
                      AppPermissionRationaleCard(
                        icon: Icons.music_note_rounded,
                        title: 'Notification Access (Music Sync)',
                        rationale:
                            'Optional: Android requires Notification Access so ARIA can mirror active song title, artist, and playback progress from Spotify or YouTube Music to your OLED display.',
                        privacyNote:
                            'Private messages, OTPs, and banking notifications are never read, stored, or transmitted.',
                        status: PermissionCardStatus.notGranted,
                        grantLabel: 'Review & Enable',
                        onRequestPermission: () =>
                            _showNotificationAccessDisclosure(
                              context,
                              controller,
                            ),
                        secondaryLabel: 'App Info (Sideload Help)',
                        onSecondary: controller.openAppInfoSettings,
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                    ],

                    if (!state.mediaSyncAvailable) ...[
                      AppCard(
                        variant: AppCardVariant.tonal,
                        leading: Icon(
                          Icons.info_outline_rounded,
                          color: theme.colorScheme.secondary,
                        ),
                        title: 'Music Sync Unavailable in This Build',
                        subtitle:
                            'System-wide media session reading is disabled in this installation. BLE pairing, battery sync, charging status, and OLED expressions remain fully available.',
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                    ],

                    if (canUseBluetooth) ...[
                      _buildDeviceDiscoveryCard(
                        context,
                        theme,
                        state,
                        controller,
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                    ],

                    _buildLiveTelemetryCard(context, theme, state),
                    const SizedBox(height: AriaSpacing.lg),

                    _buildSyncSettingsSection(
                      context,
                      state,
                      controller,
                      canUseBluetooth: canUseBluetooth,
                    ),
                    const SizedBox(height: AriaSpacing.lg),

                    VoiceLinkCard(
                      state: state,
                      controller: controller,
                      experienceState: ref.watch(ariaExperienceOrchestratorProvider),
                    ),
                    const SizedBox(height: AriaSpacing.lg),

                    _buildMiniMapNavigationCard(
                      context,
                      theme,
                      state,
                    ),
                    const SizedBox(height: AriaSpacing.lg),

                    _buildDisplayModeCard(
                      context,
                      theme,
                      state,
                      controller,
                      canUseBluetooth: canUseBluetooth,
                    ),
                    const SizedBox(height: AriaSpacing.xxl),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildConnectionOverviewCard(
    BuildContext context,
    ThemeData theme,
    CompanionState state,
    CompanionController controller, {
    required bool canUseBluetooth,
  }) {
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final reduceMotion = AriaMotion.isReducedMotion(context);
    final (badgeLabel, badgeType) = _resolveStatusBadge(state);

    final deviceName =
        state.connectedDeviceName ?? state.lastDeviceName ?? 'No device paired';
    final deviceAddress =
        state.connectedDeviceAddress ?? state.lastDeviceAddress;

    final statusSummary = !state.bluetoothSupported
        ? 'Bluetooth Low Energy is not supported on this device'
        : !state.hasBluetoothPermissions
        ? 'Bluetooth permission is required before scanning'
        : !state.bluetoothEnabled
        ? 'Bluetooth radio is currently turned off'
        : switch (state.connectionState) {
            CompanionConnectionState.connected =>
              'Connected & syncing live telemetry',
            CompanionConnectionState.connecting =>
              'Establishing BLE connection to ARIA-Orbit...',
            CompanionConnectionState.reconnecting =>
              'Reconnecting automatically to your last paired ARIA-Orbit...',
            CompanionConnectionState.scanning =>
              'Searching for nearby ARIA-Orbit peripherals...',
            CompanionConnectionState.error => 'Bluetooth connection error',
            CompanionConnectionState.disconnected =>
              state.lastDeviceAddress != null
                  ? 'Disconnected • Tap Reconnect or scan again'
                  : 'Available • Ready to discover and pair ARIA-Orbit',
          };

    final isScanning =
        state.connectionState == CompanionConnectionState.scanning;
    final isConnecting =
        state.connectionState == CompanionConnectionState.connecting;
    final isReconnecting =
        state.connectionState == CompanionConnectionState.reconnecting;
    final isTransitioning = isScanning || isConnecting || isReconnecting;

    return AppCard(
      variant: state.isConnected ? AppCardVariant.hero : AppCardVariant.elevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: state.isConnected
                        ? tokens.success.color.withValues(alpha: 0.65)
                        : colors.primary.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                  boxShadow: state.isConnected
                      ? [
                          BoxShadow(
                            color: tokens.success.color.withValues(alpha: 0.25),
                            blurRadius: 12,
                          ),
                        ]
                      : const [],
                ),
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: state.isConnected
                      ? tokens.success.container
                      : colors.primaryContainer,
                  child: Icon(
                    state.isConnected
                        ? Icons.bluetooth_connected_rounded
                        : !state.bluetoothSupported || !state.bluetoothEnabled
                        ? Icons.bluetooth_disabled_rounded
                        : Icons.bluetooth_rounded,
                    color: state.isConnected
                        ? tokens.success.onContainer
                        : colors.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: AriaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AriaSpacing.sm,
                      runSpacing: AriaSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          deviceName,
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        AppStatusBadge(
                          key: const Key('bluetooth_status_pill'),
                          label: badgeLabel,
                          type: badgeType,
                        ),
                      ],
                    ),
                    const SizedBox(height: AriaSpacing.xs),
                    Text(
                      statusSummary,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (deviceAddress != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        deviceAddress,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (isTransitioning) ...[
            const SizedBox(height: AriaSpacing.md),
            Container(
              padding: const EdgeInsets.all(AriaSpacing.md),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AriaRadius.md),
                border: Border.all(color: tokens.luminousBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isScanning
                            ? Icons.radar_rounded
                            : Icons.sync_rounded,
                        size: 16,
                        color: colors.primary,
                      ),
                      const SizedBox(width: AriaSpacing.sm),
                      Expanded(
                        child: Text(
                          isScanning
                              ? 'Scanning nearby BLE peripherals...'
                              : isReconnecting
                              ? 'Reconnecting to ${state.lastDeviceName ?? 'last paired device'}...'
                              : 'Connecting to companion device...',
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!reduceMotion) ...[
                    const SizedBox(height: AriaSpacing.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AriaRadius.pill),
                      child: LinearProgressIndicator(
                        semanticsLabel: isScanning
                            ? 'Scanning for Bluetooth devices'
                            : 'Connecting to Bluetooth companion',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (state.bluetoothSupported) ...[
            const SizedBox(height: AriaSpacing.md),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: [
                AppButton(
                  label: isScanning ? 'Stop Scan' : 'Scan for Devices',
                  icon: isScanning
                      ? Icons.stop_rounded
                      : Icons.bluetooth_searching_rounded,
                  variant: isScanning
                      ? AppButtonVariant.tonal
                      : AppButtonVariant.primary,
                  compact: true,
                  onPressed: canUseBluetooth
                      ? (isScanning
                            ? controller.stopScan
                            : controller.startScan)
                      : null,
                ),
                if (state.isConnected || state.isBusy)
                  AppButton(
                    label: 'Disconnect',
                    icon: Icons.link_off_rounded,
                    variant: AppButtonVariant.outlined,
                    compact: true,
                    onPressed: controller.disconnect,
                  )
                else if (state.lastDeviceAddress != null)
                  AppButton(
                    label: 'Reconnect',
                    icon: Icons.link_rounded,
                    variant: AppButtonVariant.outlined,
                    compact: true,
                    onPressed: canUseBluetooth
                        ? () => controller.connect(
                            state.lastDeviceAddress!,
                            name: state.lastDeviceName,
                          )
                        : null,
                  ),
              ],
            ),
          ],
          if (state.lastSyncTimestampMs > 0) ...[
            const SizedBox(height: AriaSpacing.md),
            Text(
              'Last synchronized at ${_formatTimestamp(state.lastSyncTimestampMs)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceDiscoveryCard(
    BuildContext context,
    ThemeData theme,
    CompanionState state,
    CompanionController controller,
  ) {
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isScanning =
        state.connectionState == CompanionConnectionState.scanning;

    return AppCard(
      leading: Icon(Icons.devices_rounded, color: colors.primary),
      title: 'Available Bluetooth Devices',
      subtitle: isScanning
          ? 'Searching for nearby ARIA-Orbit peripherals...'
          : 'Select ARIA-Orbit to pair and synchronize',
      child: state.discoveredDevices.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AriaSpacing.sm),
              child: Text(
                isScanning
                    ? 'Keep your ARIA-Orbit powered on and within a few meters of your phone.'
                    : 'No devices discovered yet. Tap "Scan for Devices" above to search.',
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          : Column(
              children: [
                for (int i = 0; i < state.discoveredDevices.length; i++) ...[
                  if (i > 0) const SizedBox(height: AriaSpacing.sm),
                  _buildDiscoveredDeviceTile(
                    context: context,
                    theme: theme,
                    colors: colors,
                    tokens: tokens,
                    state: state,
                    device: state.discoveredDevices[i],
                    controller: controller,
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildDiscoveredDeviceTile({
    required BuildContext context,
    required ThemeData theme,
    required ColorScheme colors,
    required AriaThemeTokens tokens,
    required CompanionState state,
    required CompanionDevice device,
    required CompanionController controller,
  }) {
    final isCurrent =
        state.isConnected && state.connectedDeviceAddress == device.address;
    final signalLabel = _signalStrengthLabel(device.rssi);

    return Container(
      padding: const EdgeInsets.all(AriaSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(
          color: isCurrent
              ? tokens.success.color.withValues(alpha: 0.45)
              : tokens.subtleBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _signalIcon(device.rssi),
                size: 20,
                color: isCurrent ? tokens.success.color : colors.primary,
              ),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${device.address} • $signalLabel (${device.rssi} dBm)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: isCurrent
                ? AppButton(
                    label: 'Disconnect',
                    icon: Icons.link_off_rounded,
                    variant: AppButtonVariant.outlined,
                    compact: true,
                    onPressed: controller.disconnect,
                  )
                : AppButton(
                    label: 'Connect',
                    icon: Icons.bluetooth_connected_rounded,
                    variant: AppButtonVariant.tonal,
                    compact: true,
                    onPressed: state.isBusy
                        ? null
                        : () => controller.connect(
                            device.address,
                            name: device.name,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveTelemetryCard(
    BuildContext context,
    ThemeData theme,
    CompanionState state,
  ) {
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final battery = state.battery;
    final media = state.media;

    final batteryText = battery != null ? '${battery.percentage}%' : 'Unknown';
    final chargingText = battery == null
        ? 'Unavailable'
        : battery.isFull && battery.isCharging
        ? 'Full (Charger Connected)'
        : battery.isCharging
        ? 'Charging'
        : 'On Battery';

    final progress = media.durationMs > 0
        ? (media.positionMs / media.durationMs).clamp(0.0, 1.0)
        : 0.0;

    return AppCard(
      leading: Icon(Icons.sync_rounded, color: colors.primary),
      title: 'Live Companion Telemetry',
      subtitle: 'Real-time phone battery and media session state',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    battery?.isCharging == true
                        ? Icons.battery_charging_full_rounded
                        : Icons.battery_std_rounded,
                    color: battery?.isCharging == true
                        ? tokens.success.color
                        : colors.primary,
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  Flexible(
                    child: Text(
                      'Phone Battery: $batteryText',
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              AppStatusBadge(
                label: chargingText,
                type: battery?.isCharging == true
                    ? StatusType.success
                    : battery == null
                    ? StatusType.offline
                    : StatusType.warning,
                showDot: false,
              ),
            ],
          ),
          Divider(height: 24, color: tokens.subtleBorder),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  media.isPlaying
                      ? Icons.music_note_rounded
                      : media.isPaused
                      ? Icons.pause_circle_outline_rounded
                      : Icons.music_off_rounded,
                  color: media.isPlaying
                      ? colors.secondary
                      : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.isStopped || media.title.isEmpty
                          ? 'No active media playback'
                          : media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!media.isStopped && media.artist.isNotEmpty)
                      Text(
                        media.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AriaSpacing.sm),
              AppStatusBadge(
                label: media.isPlaying
                    ? 'Playing'
                    : media.isPaused
                    ? 'Paused'
                    : 'Stopped',
                type: media.isPlaying
                    ? StatusType.success
                    : media.isPaused
                    ? StatusType.warning
                    : StatusType.offline,
                showDot: false,
              ),
            ],
          ),
          if (!media.isStopped && media.durationMs > 0) ...[
            const SizedBox(height: AriaSpacing.md),
            ClipRRect(
              borderRadius: BorderRadius.circular(AriaRadius.pill),
              child: LinearProgressIndicator(
                value: progress,
                semanticsLabel: 'Media playback progress',
                semanticsValue: '${(progress * 100).round()}%',
              ),
            ),
            const SizedBox(height: AriaSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatDuration(media.positionMs),
                  style: theme.textTheme.labelSmall,
                ),
                Text(
                  _formatDuration(media.durationMs),
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSyncSettingsSection(
    BuildContext context,
    CompanionState state,
    CompanionController controller, {
    required bool canUseBluetooth,
  }) {
    return AppSettingsSection(
      title: 'Synchronization Settings',
      children: [
        AppToggleRow(
          icon: Icons.autorenew_rounded,
          title: 'Automatic Reconnection',
          subtitle:
              'Automatically reconnect to the last paired ARIA-Orbit device',
          value: state.autoReconnect,
          enabled: state.bluetoothSupported,
          onChanged: controller.setAutoReconnect,
        ),
        AppToggleRow(
          icon: Icons.battery_charging_full_rounded,
          title: 'Battery Synchronization',
          subtitle:
              'Send real-time phone battery percentage and charging state',
          value: state.batterySyncEnabled,
          enabled: state.bluetoothSupported,
          onChanged: controller.setBatterySyncEnabled,
        ),
        AppToggleRow(
          icon: Icons.music_note_rounded,
          title: 'Music Synchronization',
          subtitle: state.mediaSyncAvailable
              ? 'Detect Spotify, YouTube Music, and other media sessions'
              : 'Unavailable in this build',
          value: state.mediaSyncAvailable && state.musicSyncEnabled,
          enabled: state.mediaSyncAvailable && state.bluetoothSupported,
          onChanged: state.mediaSyncAvailable
              ? controller.setMusicSyncEnabled
              : null,
        ),
        if (state.mediaSyncAvailable)
          AppSettingsRow(
            icon: Icons.notifications_active_outlined,
            title: 'Notification Access Permission',
            subtitle: state.hasNotificationAccess
                ? 'Granted for media session detection'
                : 'Not granted — review privacy disclosure & Android 13+ sideload steps',
            trailing: AppStatusBadge(
              label: state.hasNotificationAccess ? 'Granted' : 'Setup',
              type: state.hasNotificationAccess
                  ? StatusType.success
                  : StatusType.warning,
              showDot: false,
            ),
            onTap: () => _showNotificationAccessDisclosure(context, controller),
          ),
        if (!canUseBluetooth && state.bluetoothSupported)
          AppSettingsRow(
            icon: Icons.settings_bluetooth_rounded,
            title: 'Android Bluetooth Settings',
            subtitle: 'Open system Bluetooth settings to manage pairing',
            onTap: controller.openBluetoothSettings,
          ),
      ],
    );
  }

  Widget _buildMiniMapNavigationCard(
    BuildContext context,
    ThemeData theme,
    CompanionState state,
  ) {
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final navState = ref.watch(navigationControllerProvider);
    final navCtrl = ref.read(navigationControllerProvider.notifier);
    final transport = navState.transport ?? state.mapTransport;
    final gmaps = navState.googleMapsStatus;

    final (fwLabel, fwType) = !state.isConnected
        ? ('BLE: Disconnected', StatusType.offline)
        : transport.isOutdatedFirmware
        ? ('FW: Outdated (V1)', StatusType.warning)
        : transport.isFirmwareCompatible
        ? ('FW: Connected (v${transport.firmwareProtocolVersion ?? 2})', StatusType.success)
        : ('FW: Checking...', StatusType.info);

    final (notifLabel, notifType) = !state.mediaSyncAvailable
        ? ('Notif Access: Diagnostic Off', StatusType.offline)
        : state.hasNotificationAccess
        ? ('Notif Access: Granted', StatusType.success)
        : ('Notif Access: Setup Needed', StatusType.warning);

    final (locPermLabel, locPermType) = !navState.hasAnyLocationPermission
        ? ('Location Perm: Needed', StatusType.warning)
        : navState.hasApproximateOnly
        ? ('Location Perm: Approx Only', StatusType.warning)
        : !navState.gpsEnabled
        ? ('GPS: Disabled', StatusType.warning)
        : ('Location Perm: Precise', StatusType.success);

    final (gpsLabel, gpsType) = switch (navState.gpsQuality) {
      'good' => ('GPS Good', StatusType.success),
      'approximate' => ('GPS Approx', StatusType.warning),
      _ => ('No GPS', StatusType.offline),
    };

    final activeSourceLabel = switch (navState.activeSource) {
      ActiveNavigationSource.googleMaps => 'Google Maps Companion',
      ActiveNavigationSource.ariaOsm => 'ARIA OSM Navigation',
      ActiveNavigationSource.none =>
        gmaps.isActive ? 'Google Maps Waiting BLE' : 'Idle',
    };

    final routeGeometryLabel = switch (navState.activeSource) {
      ActiveNavigationSource.ariaOsm when navState.hasRouteGeometry =>
        'ARIA Route (OSRM Polyline)',
      ActiveNavigationSource.googleMaps =>
        navState.surroundingRoadCount > 0
            ? 'Google Turns + OSM Roads (${navState.surroundingRoadCount})'
            : 'Google Turns Only (No Route Polyline)',
      _ => 'Not Active',
    };

    final ackSummary = transport.lastAckFrameId > 0
        ? 'Frame #${transport.lastAckFrameId} (${transport.lastAckStatus == 0 ? "OK" : "Err ${transport.lastAckStatus}"})'
        : 'None yet';

    final navBadge = navState.isTestMode
        ? 'TEST MODE'
        : navState.activeSource == ActiveNavigationSource.googleMaps
        ? 'GMAPS LIVE'
        : navState.isNavigating
        ? 'ARIA LIVE'
        : 'IDLE';

    final speedStr = navState.speedKmh != null
        ? '${navState.speedKmh!.round()} km/h'
        : '-- km/h';

    final gmapsAgeText = (gmaps.isActive && gmaps.lastUpdateAgeMs != null)
        ? ' • Maps ${(gmaps.lastUpdateAgeMs! / 1000).toStringAsFixed(0)}s ago'
        : '';

    final selectedSource = navState.providerSettings.navigationSource;

    return AppCard(
      leading: Icon(Icons.navigation_rounded, color: colors.primary),
      title: 'Live MiniMap & Google Maps Companion',
      subtitle:
          'Auto-sync Google Maps turn notifications + live GPS OpenStreetMap roads to ARIA-Orbit',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AriaSpacing.xs,
            runSpacing: AriaSpacing.xs,
            children: [
              AppStatusBadge(label: fwLabel, type: fwType),
              AppStatusBadge(label: notifLabel, type: notifType),
              AppStatusBadge(label: locPermLabel, type: locPermType),
              AppStatusBadge(label: gpsLabel, type: gpsType),
            ],
          ),
          if (!state.hasNotificationAccess && state.mediaSyncAvailable) ...[
            const SizedBox(height: AriaSpacing.sm),
            AppButton(
              label: 'Grant Notification Access',
              icon: Icons.notifications_active_outlined,
              variant: AppButtonVariant.outlined,
              compact: true,
              onPressed: () => _showNotificationAccessDisclosure(
                context,
                ref.read(companionControllerProvider.notifier),
              ),
            ),
          ],
          if (!navState.hasFineLocation || !navState.gpsEnabled) ...[
            const SizedBox(height: AriaSpacing.xs),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.xs,
              children: [
                if (!navState.hasFineLocation)
                  AppButton(
                    label: 'Allow Location Permission',
                    icon: Icons.my_location_rounded,
                    variant: AppButtonVariant.outlined,
                    compact: true,
                    onPressed: navCtrl.requestLocationPermission,
                  ),
                if (!navState.gpsEnabled)
                  AppButton(
                    label: 'Open GPS Settings',
                    icon: Icons.gps_fixed_rounded,
                    variant: AppButtonVariant.outlined,
                    compact: true,
                    onPressed: navCtrl.openLocationSettings,
                  ),
              ],
            ),
          ],
          Divider(height: 24, color: tokens.subtleBorder),
          Text(
            'Navigation Source',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: NavigationSourcePreference.values.map((src) {
              final selected = selectedSource == src;
              return _TactilePillButton(
                label: src.label,
                selected: selected,
                enabled: true,
                semanticLabel:
                    '${src.label} navigation source${selected ? ", selected" : ""}',
                onTap: () => navCtrl.setNavigationSource(src),
              );
            }).toList(),
          ),
          const SizedBox(height: AriaSpacing.xs),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatically detect Google Maps navigation'),
            subtitle: const Text(
              'Monitor com.google.android.apps.maps turn notifications only',
            ),
            value: navState.providerSettings.autoDetectGoogleMaps,
            onChanged: selectedSource == NavigationSourcePreference.autoGoogleMaps
                ? navCtrl.setAutoDetectGoogleMaps
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable Live Navigation Display'),
            subtitle: const Text(
              'Transmit 128×64 monochrome map frames while navigating',
            ),
            value: navState.providerSettings.liveNavDisplayEnabled,
            onChanged: (val) => navCtrl.updateProviderSettings(
              navState.providerSettings.copyWith(liveNavDisplayEnabled: val),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatic Navigation Display Switching'),
            subtitle: const Text(
              'Priority: Active Navigation > Music > Orbit V1 Expressions',
            ),
            value: navState.providerSettings.autoSwitchNavDisplay,
            onChanged: (val) => navCtrl.updateProviderSettings(
              navState.providerSettings.copyWith(autoSwitchNavDisplay: val),
            ),
          ),
          if (selectedSource == NavigationSourcePreference.autoGoogleMaps) ...[
            const SizedBox(height: AriaSpacing.xs),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppButton(
                  label: navState.isGoogleMapsArmed
                      ? 'Google Maps Companion Armed'
                      : 'Activate Google Maps Companion',
                  icon: navState.isGoogleMapsArmed
                      ? Icons.check_circle_outline_rounded
                      : Icons.play_circle_outline_rounded,
                  variant: navState.backgroundLocationBlocked
                      ? AppButtonVariant.primary
                      : AppButtonVariant.outlined,
                  compact: true,
                  onPressed: navCtrl.armGoogleMapsCompanion,
                ),
                if (navState.backgroundLocationBlocked)
                  Text(
                    'Tap above so Android allows live GPS tracking before switching to Google Maps',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tokens.warning.color,
                    ),
                  ),
              ],
            ),
          ],
          Divider(height: 24, color: tokens.subtleBorder),
          Container(
            padding: const EdgeInsets.all(AriaSpacing.sm),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AriaRadius.md),
              border: Border.all(color: tokens.subtleBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Source: $activeSourceLabel',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Route Geometry: $routeGeometryLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  navState.upcomingInstruction.isNotEmpty
                      ? navState.upcomingInstruction
                      : gmaps.isActive && !state.isConnected
                      ? '${gmaps.instruction.isNotEmpty ? gmaps.instruction : "Google Maps active"} (connect ARIA-Orbit to stream OLED)'
                      : 'Waiting for Google Maps or ARIA route',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (navState.upcomingRoadName.isNotEmpty)
                      navState.upcomingRoadName,
                    'Speed $speedStr',
                    if (gmaps.remainingDurationText != null)
                      gmaps.remainingDurationText!,
                    if (gmaps.remainingDistanceText != null)
                      gmaps.remainingDistanceText!,
                    if (gmaps.etaText != null) 'ETA ${gmaps.etaText}',
                  ].join(' • '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.sm),
          OledPreview(
            frameBytes: navState.oledFrameBytes,
            badgeLabel: navBadge,
          ),
          const SizedBox(height: AriaSpacing.sm),
          Text(
            'Status: ${transport.transmissionStatus}$gmapsAgeText',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Rate: ${transport.measuredFps.toStringAsFixed(1)} FPS • Last ACK: $ackSummary',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Diagnostics: MTU ${transport.negotiatedMtu} (${transport.maxAttPayload}B/pkt) • Sent ${transport.framesSent} • Ack ${transport.framesAcked} • Reject ${transport.framesRejected} • Skip ${transport.framesSkipped}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AriaSpacing.md),
          AppButton(
            label: 'Open MiniMap Navigation',
            icon: Icons.map_outlined,
            variant: AppButtonVariant.tonal,
            compact: true,
            onPressed: () {
              final router = GoRouter.maybeOf(context);
              router?.push(AppConstants.routeNavigation);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDisplayModeCard(
    BuildContext context,
    ThemeData theme,
    CompanionState state,
    CompanionController controller, {
    required bool canUseBluetooth,
  }) {
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final controlsActive = canUseBluetooth && state.isConnected;

    return AppCard(
      leading: Icon(Icons.display_settings_rounded, color: colors.primary),
      title: 'SENTIENT Display & Expression Control',
      subtitle: controlsActive
          ? '${state.mapTransport.displayType.toUpperCase()} ${state.mapTransport.displayWidth}x${state.mapTransport.displayHeight} • FW v${state.mapTransport.firmwareVersion} • ${state.mapTransport.expressionCount} expressions'
          : 'Connect to ARIA-Orbit to control display modes, themes, and 76 expressions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: SentientCircularPreview(state: state, size: 156)),
          const SizedBox(height: AriaSpacing.md),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => context.push(AppConstants.routeExpressionStudio),
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('Open SENTIENT Studio (76)'),
              ),
              if (controlsActive)
                OutlinedButton.icon(
                  onPressed: () => controller.runDemo('showcase'),
                  icon: const Icon(Icons.slideshow_rounded, size: 18),
                  label: const Text('Run Demo Showcase'),
                ),
            ],
          ),
          const SizedBox(height: AriaSpacing.sm),
          Text(
            'Audio HW: ${state.mapTransport.micPinReserved ? "I2S Mic/Amp Pins Reserved (Voice Phase)" : "OLED Only"}',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: AriaSpacing.md),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: CompanionDisplayMode.values.map((mode) {
              final selected = state.displayMode == mode;
              final enabled = state.bluetoothSupported;
              return _TactilePillButton(
                label: mode.label,
                selected: selected,
                enabled: enabled,
                semanticLabel:
                    '${mode.label} OLED mode${selected ? ", selected" : ""}',
                onTap: enabled ? () => controller.setDisplayMode(mode) : null,
              );
            }).toList(),
          ),
          if (controlsActive) ...[
            Divider(height: 24, color: tokens.subtleBorder),
            Text(
              'Theme (${findSentientTheme(state.themeId).name})',
              style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: AriaSpacing.xs),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: kSentientThemes.take(5).map((th) {
                return ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: th.primary, radius: 7),
                  label: Text(th.name),
                  selected: state.themeId == th.id,
                  onSelected: (_) => controller.setTheme(th.id),
                );
              }).toList(),
            ),
            Divider(height: 24, color: tokens.subtleBorder),
            Text(
              'Quick Expression Test',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AriaSpacing.sm),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: _quickExpressions.map((item) {
                final (code, label, icon) = item;
                final isSelected = _lastExpressionSent == code;
                final isSending = _sendingExpression == code;
                return _TactilePillButton(
                  label: label,
                  icon: icon,
                  selected: isSelected,
                  isLoading: isSending,
                  enabled: _sendingExpression == null,
                  semanticLabel: 'Send $label expression to ARIA-Orbit',
                  onTap: _sendingExpression != null
                      ? null
                      : () async {
                          setState(() => _sendingExpression = code);
                          final ok = await controller.sendExpression(code);
                          if (!context.mounted) return;
                          setState(() {
                            _sendingExpression = null;
                            _lastExpressionSent = ok ? code : null;
                          });
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Sent "$label" expression to ARIA-Orbit.'
                                    : 'Could not send expression — check BLE link.',
                              ),
                              duration: const Duration(seconds: 2),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showNotificationAccessDisclosure(
    BuildContext context,
    CompanionController controller,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    final action = await showAppBottomSheet<String>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Notification Access & Android 13+ Guide',
        subtitle: 'Optional permission for Spotify / YouTube Music OLED sync',
        icon: Icons.music_note_rounded,
        footer: Wrap(
          spacing: AriaSpacing.sm,
          runSpacing: AriaSpacing.sm,
          alignment: WrapAlignment.end,
          children: [
            AppButton(
              label: 'Cancel',
              variant: AppButtonVariant.ghost,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop('cancel'),
            ),
            AppButton(
              label: 'Open App Info',
              icon: Icons.info_outline_rounded,
              variant: AppButtonVariant.outlined,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop('app_info'),
            ),
            AppButton(
              label: 'Notification Access Settings',
              icon: Icons.notifications_active_outlined,
              variant: AppButtonVariant.primary,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop('settings'),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(AriaSpacing.md),
              decoration: BoxDecoration(
                color: tokens.success.container.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(AriaRadius.md),
                border: Border.all(
                  color: tokens.success.color.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: tokens.success.onContainer,
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  Expanded(
                    child: Text(
                      'ARIA reads only active media playback metadata (title, artist, duration, position, play/pause). Private messages, OTPs, banking alerts, and unrelated notifications are never read, stored, or transmitted.',
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.success.onContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),
            Text(
              'If the toggle is greyed out ("Restricted setting" on sideloaded Android 13+ APKs):',
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AriaSpacing.md),
            _ManualStepItem(
              stepNumber: 1,
              text: 'Tap "Open App Info" below to open ARIA\'s system App Info page.',
              colors: colors,
              tokens: tokens,
            ),
            const SizedBox(height: AriaSpacing.sm),
            _ManualStepItem(
              stepNumber: 2,
              text:
                  'Tap the ⋮ menu (top-right) → "Allow restricted settings" and confirm with your device lock screen.',
              colors: colors,
              tokens: tokens,
            ),
            const SizedBox(height: AriaSpacing.sm),
            _ManualStepItem(
              stepNumber: 3,
              text:
                  'Return to ARIA, tap "Notification Access Settings", and switch on Notification Access for ARIA.',
              colors: colors,
              tokens: tokens,
            ),
          ],
        ),
      ),
    );
    if (action == 'app_info') {
      await controller.openAppInfoSettings();
    } else if (action == 'settings') {
      await controller.openNotificationAccessSettings();
    }
  }

  String _signalStrengthLabel(int rssi) {
    if (rssi >= -60) return 'Strong';
    if (rssi >= -75) return 'Good';
    if (rssi >= -88) return 'Fair';
    return 'Weak';
  }

  IconData _signalIcon(int rssi) {
    if (rssi >= -65) return Icons.signal_cellular_4_bar_rounded;
    if (rssi >= -80) return Icons.network_cell_rounded;
    return Icons.signal_cellular_alt_1_bar_rounded;
  }

  String _formatDuration(int ms) {
    final totalSeconds = (ms / 1000).floor().clamp(0, 86400);
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String _formatTimestamp(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
}

class _TactilePillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final bool enabled;
  final bool isLoading;
  final String semanticLabel;
  final VoidCallback? onTap;

  const _TactilePillButton({
    required this.label,
    this.icon,
    required this.selected,
    required this.enabled,
    this.isLoading = false,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    final Color bg = selected
        ? colors.primaryContainer
        : colors.surfaceContainerLow;
    final Color fg = !enabled
        ? colors.onSurfaceVariant.withValues(alpha: 0.45)
        : (selected ? colors.onPrimaryContainer : colors.onSurface);
    final Color border = selected
        ? colors.primary.withValues(alpha: 0.55)
        : tokens.luminousBorder;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled && onTap != null,
      label: semanticLabel,
      child: AriaTactileScale(
        enabled: enabled && onTap != null,
        pressedScale: 0.96,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: AriaRadius.badge,
            side: BorderSide(color: border, width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: AriaRadius.badge,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AriaSpacing.minTouchTarget,
                minWidth: AriaSpacing.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.md,
                  vertical: AriaSpacing.sm,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isLoading) ...[
                      SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: 7),
                    ] else if (icon != null) ...[
                      Icon(icon, size: 17, color: fg),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: fg,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ManualStepItem extends StatelessWidget {
  final int stepNumber;
  final String text;
  final ColorScheme colors;
  final AriaThemeTokens tokens;

  const _ManualStepItem({
    required this.stepNumber,
    required this.text,
    required this.colors,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AriaSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(color: tokens.subtleBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$stepNumber',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AriaSpacing.md),
          Expanded(
            child: Text(
              text,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
