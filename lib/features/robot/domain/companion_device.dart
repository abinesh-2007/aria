/// Represents a discovered or previously paired ARIA-Orbit BLE companion device.
class CompanionDevice {
  final String address;
  final String name;
  final int rssi;
  final bool isCompatible;

  const CompanionDevice({
    required this.address,
    required this.name,
    this.rssi = 0,
    this.isCompatible = true,
  });

  factory CompanionDevice.fromMap(Map<Object?, Object?> map) {
    return CompanionDevice(
      address: (map['address'] as String?) ?? '',
      name: (map['name'] as String?) ?? 'ARIA-Orbit',
      rssi: (map['rssi'] as num?)?.toInt() ?? 0,
      isCompatible: (map['isCompatible'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
        'address': address,
        'name': name,
        'rssi': rssi,
        'isCompatible': isCompatible,
      };
}
