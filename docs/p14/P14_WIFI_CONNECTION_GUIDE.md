# P14 Wi-Fi Connection & Provisioning Guide (`P14_WIFI_CONNECTION_GUIDE.md`)

## 1. Supported Topologies
1. **Shared 2.4 GHz Wi-Fi / Phone Hotspot (Recommended)**:
   - Connect phone and ESP32-C3 to the same 2.4 GHz router or phone hotspot.
   - Preserves phone internet access for SearchMob and OSRM/Nominatim navigation.
2. **ESP32 SoftAP (`ARIA-Orbit-Audio`, `192.168.4.1:8765`)**:
   - Activated via **Robot SoftAP** button (`VL|NET|AP`) when no router/hotspot is available.
   - Uses a per-device MAC-derived WPA2 passphrase (never hardcoded).

## 2. First-Time Setup Flow in ARIA
1. Pair **ARIA-Orbit** over BLE in **Settings -> Bluetooth Companion**.
2. Scroll to **VoiceLink Hardware Audio** and tap **Setup Wi-Fi**.
3. Enter your 2.4 GHz Wi-Fi or Hotspot SSID and password -> **Provision & Connect**.
4. Wait for the `Wi-Fi: Wi-Fi Connected (<IP>)` chip, then tap **Connect Audio** (or let BLE `0x83` auto-connect).
5. `Audio Linked` badge confirms HMAC-SHA256 authentication and AES-256-CTR stream readiness.

## 3. Internet Preservation
`VoiceLinkTransportClient.createWifiScopedSocket()` binds the local TCP socket to the active Wi-Fi `Network.socketFactory` without calling `ConnectivityManager.bindProcessToNetwork`, so cellular/internet traffic for SearchMob and navigation remains undisturbed.
