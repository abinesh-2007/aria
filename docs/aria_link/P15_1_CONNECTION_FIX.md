# P15.1 ARIA Link — Connection Fix

## 1. Robot Direct Wi-Fi (Android 10+ `WifiNetworkSpecifier`)
1. Added `CHANGE_NETWORK_STATE` and `ACCESS_WIFI_STATE` to `android/app/src/main/AndroidManifest.xml`.
2. Firmware (`BleCompanionV3.cpp`) sends `RESP_SOFTAP_INFO (0x85)` over BLE after authenticated `VL|NET|AP`, carrying IP, TCP port, SSID (`ARIA-Orbit-Audio`), and the passphrase XOR-masked with `SHA-256(linkKey || "ARIA-SOFTAP")`.
3. `RobotDirectWifiConnector.kt` decodes `SoftApInfo`, requests the local-only network via `ConnectivityManager.requestNetwork` (`WifiNetworkSpecifier`, no `NET_CAPABILITY_INTERNET` required), waits for `onLinkPropertiesChanged` with an IPv4 route, and supplies the bound `Network` object to `VoiceLinkTransportClient.connect(..., targetNetwork)`.
4. Process-wide `bindProcessToNetwork` is intentionally avoided so normal internet / SearchMob routes remain available where Android permits.
5. `ENETUNREACH` and related socket errors are translated into actionable user guidance while preserving the raw error in Diagnostics.

## 2. Phone Hotspot & Same Wi-Fi Modes
- Phone Hotspot mode guides the user to enable a 2.4 GHz hotspot and provisions credentials to the ESP32 in `WIFI_STA` mode.
- Same Wi-Fi mode connects the ESP32 in `WIFI_STA` mode using the robot's assigned DHCP IP (never hardcoding `192.168.4.1` in station mode).
