import 'package:flutter/material.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../domain/aria_link_state.dart';
import '../../domain/companion_state.dart';
import '../controllers/aria_link_controller.dart';
import '../controllers/companion_controller.dart';

class AriaLinkConnectionCard extends StatefulWidget {
  final CompanionState companionState;
  final AriaLinkState linkState;
  final CompanionController companionController;
  final AriaLinkController linkController;

  const AriaLinkConnectionCard({
    super.key,
    required this.companionState,
    required this.linkState,
    required this.companionController,
    required this.linkController,
  });

  @override
  State<AriaLinkConnectionCard> createState() => _AriaLinkConnectionCardState();
}

class _AriaLinkConnectionCardState extends State<AriaLinkConnectionCard> {
  late final TextEditingController _ssidController;
  late final TextEditingController _passController;

  @override
  void initState() {
    super.initState();
    _ssidController = TextEditingController(
      text: widget.companionState.voiceLink.wifiSsid,
    );
    _passController = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant AriaLinkConnectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newSsid = widget.companionState.voiceLink.wifiSsid;
    if (_ssidController.text.isEmpty && newSsid.isNotEmpty) {
      _ssidController.text = newSsid;
    }
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passController.dispose();
    super.dispose();
  }

  (String, StatusType) _overallConnectionBadge() {
    final c = widget.companionState;
    final vl = c.voiceLink;
    if (c.connectionState == CompanionConnectionState.disconnected) {
      return ('Bluetooth Disconnected', StatusType.offline);
    }
    if (c.connectionState == CompanionConnectionState.scanning ||
        c.connectionState == CompanionConnectionState.connecting) {
      return ('Connecting BLE', StatusType.warning);
    }
    if (c.connectionState == CompanionConnectionState.reconnecting) {
      return ('Reconnecting', StatusType.warning);
    }
    if (c.connectionState == CompanionConnectionState.error) {
      return ('BLE Error', StatusType.error);
    }
    if (vl.audioWifiConnected && vl.audioAuthenticated) {
      return ('Voice Ready', StatusType.success);
    }
    if (vl.audioWifiConnected) {
      return ('Authenticating Audio', StatusType.warning);
    }
    if (vl.directWifiState == 'waiting_for_approval') {
      return ('Waiting Wi-Fi Approval', StatusType.warning);
    }
    if (vl.netState == 1) {
      return ('Robot Wi-Fi Starting', StatusType.warning);
    }
    if (vl.netState == 3) {
      return ('Robot AP Ready', StatusType.info);
    }
    if (vl.netState == 2) {
      return ('Robot Server Reachable', StatusType.info);
    }
    if (vl.bleAuthenticated) {
      return ('BLE Authenticated', StatusType.info);
    }
    return ('Bluetooth Connected', StatusType.info);
  }

  @override
  Widget build(BuildContext context) {
    final comp = widget.companionState;
    final vl = comp.voiceLink;
    final badge = _overallConnectionBadge();
    final errText = widget.linkState.errorMessage ?? vl.audioWifiError;

    return AppCard(
      key: const Key('aria_link_connection_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hub_outlined, size: 20),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: Text(
                  'Hardware Connection',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              AppStatusBadge(
                key: const Key('aria_link_readiness_badge'),
                label: badge.$1,
                type: badge.$2,
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.md),

          // 1. Bluetooth Connection Row
          Text(
            '1. Bluetooth Control Link',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: AriaSpacing.xs),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              if (!comp.isConnected)
                FilledButton.icon(
                  key: const Key('aria_link_connect_robot_btn'),
                  onPressed: widget.linkController.connectRobot,
                  icon: const Icon(Icons.bluetooth_searching, size: 18),
                  label: Text(
                    comp.connectionState == CompanionConnectionState.scanning
                        ? 'Scanning...'
                        : 'Connect Robot',
                  ),
                ),
              if (comp.isConnected)
                OutlinedButton.icon(
                  key: const Key('aria_link_disconnect_robot_btn'),
                  onPressed: widget.companionController.disconnect,
                  icon: const Icon(Icons.bluetooth_disabled, size: 18),
                  label: const Text('Disconnect'),
                ),
              if (!comp.isConnected)
                OutlinedButton.icon(
                  onPressed: widget.companionController.startScan,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Scan / Retry'),
                ),
            ],
          ),

          if (!comp.isConnected && comp.discoveredDevices.isNotEmpty) ...[
            const SizedBox(height: AriaSpacing.sm),
            ...comp.discoveredDevices.map(
              (d) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.memory, size: 20),
                title: Text(d.name),
                subtitle: Text('${d.address} • ${d.rssi} dBm'),
                trailing: FilledButton.tonal(
                  onPressed: () => widget.companionController.connect(
                    d.address,
                    name: d.name,
                  ),
                  child: const Text('Connect'),
                ),
              ),
            ),
          ],

          const Divider(height: AriaSpacing.lg),

          // 2. Wi-Fi Audio Method Selector
          Text(
            '2. Wi-Fi Audio Transport',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: AriaSpacing.xs),
          SegmentedButton<AriaLinkWifiMethod>(
            key: const Key('aria_link_wifi_method_seg'),
            segments: const [
              ButtonSegment(
                value: AriaLinkWifiMethod.robotDirect,
                label: Text('Direct'),
                icon: Icon(Icons.wifi_tethering, size: 16),
              ),
              ButtonSegment(
                value: AriaLinkWifiMethod.phoneHotspot,
                label: Text('Hotspot'),
                icon: Icon(Icons.portable_wifi_off, size: 16),
              ),
              ButtonSegment(
                value: AriaLinkWifiMethod.sameWifi,
                label: Text('Same Wi-Fi'),
                icon: Icon(Icons.router_outlined, size: 16),
              ),
            ],
            selected: {widget.linkState.wifiMethod},
            onSelectionChanged: (sel) {
              if (sel.isNotEmpty) {
                widget.linkController.setWifiMethod(sel.first);
              }
            },
          ),
          const SizedBox(height: AriaSpacing.sm),

          if (widget.linkState.wifiMethod == AriaLinkWifiMethod.robotDirect) ...[
            Text(
              'Starts the robot SoftAP (ARIA-Orbit-Audio) and requests Android Wi-Fi approval for local-only audio.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (vl.phoneHotspotActive) ...[
              const SizedBox(height: AriaSpacing.xs),
              Text(
                'Phone hotspot is currently ON. Disable your hotspot manually or switch to Phone Hotspot mode.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ],
          ] else ...[
            Text(
              widget.linkState.wifiMethod == AriaLinkWifiMethod.phoneHotspot
                  ? 'Enable a 2.4 GHz Personal Hotspot on this phone, then enter its SSID and password below.'
                  : 'Connect this phone to a 2.4 GHz Wi-Fi network without client isolation, then enter its SSID and password.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AriaSpacing.sm),
            TextField(
              key: const Key('aria_link_wifi_ssid_input'),
              controller: _ssidController,
              decoration: const InputDecoration(
                labelText: '2.4 GHz Wi-Fi / Hotspot SSID',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: AriaSpacing.xs),
            TextField(
              key: const Key('aria_link_wifi_pass_input'),
              controller: _passController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Wi-Fi Password',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],

          const SizedBox(height: AriaSpacing.sm),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              FilledButton.icon(
                key: const Key('aria_link_connect_wifi_btn'),
                onPressed: comp.isConnected
                    ? () => widget.linkController.connectWifi(
                          ssid: _ssidController.text,
                          password: _passController.text,
                        )
                    : null,
                icon: const Icon(Icons.wifi_lock, size: 18),
                label: Text(
                  vl.audioWifiConnected ? 'Reconnect Wi-Fi' : 'Connect Wi-Fi',
                ),
              ),
              if (vl.audioWifiConnected || vl.netState != 0)
                OutlinedButton(
                  onPressed: widget.linkController.disconnectWifi,
                  child: const Text('Disconnect Wi-Fi'),
                ),
              OutlinedButton.icon(
                onPressed: widget.companionController.openWifiSettings,
                icon: const Icon(Icons.settings_ethernet, size: 16),
                label: const Text('Phone Wi-Fi Settings'),
              ),
            ],
          ),

          const SizedBox(height: AriaSpacing.sm),
          Wrap(
            spacing: AriaSpacing.xs,
            runSpacing: AriaSpacing.xs,
            children: [
              AppStatusBadge(
                label: 'BLE: ${comp.isConnected ? (vl.bleAuthenticated ? "Auth OK" : "Connected") : "Off"}',
                type: comp.isConnected ? StatusType.success : StatusType.offline,
              ),
              AppStatusBadge(
                label: 'Wi-Fi: ${vl.netStateLabel}',
                type: (vl.netState == 2 || vl.netState == 3)
                    ? StatusType.info
                    : StatusType.offline,
              ),
              AppStatusBadge(
                label: 'VL02 Audio: ${vl.audioWifiConnected ? "Ready" : "Unavailable"}',
                type: vl.audioWifiConnected ? StatusType.success : StatusType.warning,
              ),
              if (vl.robotIp.isNotEmpty && vl.robotIp != '0.0.0.0')
                AppStatusBadge(
                  label: '${vl.robotIp}:${vl.audioPort}',
                  type: StatusType.offline,
                ),
            ],
          ),

          if (errText != null && errText.isNotEmpty) ...[
            const SizedBox(height: AriaSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AriaSpacing.sm),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                errText,
                key: const Key('aria_link_error_banner'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
