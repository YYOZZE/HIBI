import 'models/transfer_device.dart';

/// 传输页发现到的附近设备。MCP 只读这份名单，不另开发现端口。
class TransferDeviceHub {
  TransferDeviceHub._();

  static List<TransferDevice> devices = const [];

  static void publish(List<TransferDevice> next) {
    devices = List<TransferDevice>.unmodifiable(next);
  }

  /// 与传输页一致：超过 45 秒没再广播的设备视为不在旁边。
  static List<TransferDevice> get fresh {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 45));
    return devices.where((d) => !d.lastSeen.isBefore(cutoff)).toList();
  }
}
