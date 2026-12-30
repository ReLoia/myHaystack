import 'package:flutter/material.dart';

class BatteryIcon extends StatelessWidget {
  final int? status;
  final double? size;
  const BatteryIcon(this.status, {super.key, this.size});

  @override
  Widget build(BuildContext context) {
    final (batteryIcon, batteryColor) = switch (status) {
      0 => (Icons.battery_full_rounded, Colors.green),
      1 => (Icons.battery_6_bar_rounded, Colors.amber),
      2 => (Icons.battery_3_bar_rounded, Colors.orange),
      _ => (Icons.battery_alert_rounded, Colors.red),
    };

    return Icon(batteryIcon, color: batteryColor, size: size);
  }
}
