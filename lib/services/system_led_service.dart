import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:luci_mobile/services/interfaces/api_service_interface.dart';
import 'package:luci_mobile/state/router_session.dart';
import 'package:luci_mobile/utils/uci_values.dart';

/// One GPIO LED on the router, as `/sys/class/leds` exposes it and
/// `/etc/config/system` persists it.
@immutable
class RouterLed {
  const RouterLed({
    required this.sysfs,
    required this.labelKey,
    this.trigger = 'none',
    this.brightness = 255,
  });

  /// The sysfs name, e.g. `red` — the UCI `led` section's `sysfs` option.
  final String sysfs;

  /// Key into the localizations for a human name.
  final String labelKey;

  /// The active trigger: `none`, `heartbeat`, `timer`, `default-on`,
  /// `netdev` …
  final String trigger;

  /// 0–255 while trigger is `none`.
  final int brightness;

  RouterLed copyWith({String? trigger, int? brightness}) => RouterLed(
    sysfs: sysfs,
    labelKey: labelKey,
    trigger: trigger ?? this.trigger,
    brightness: brightness ?? this.brightness,
  );

  @override
  bool operator ==(Object other) =>
      other is RouterLed &&
      other.sysfs == sysfs &&
      other.trigger == trigger &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(sysfs, trigger, brightness);
}

/// The triggers worth offering. OpenWrt has dozens (one per driver); these
/// are the ones that make sense for a status LED on any router.
const ledTriggerChoices = <String, String>{
  'none': 'ledTriggerNone',
  'default-on': 'ledTriggerDefaultOn',
  'heartbeat': 'ledTriggerHeartbeat',
  'timer': 'ledTriggerTimer',
};

/// Reads and writes the router's GPIO status LEDs.
///
/// Persistence goes through `/etc/config/system` `led` sections — the same
/// place LuCI's own LED settings page writes, so values set here survive a
/// reboot and stay visible in the web UI. Reading uses `uci.get` first and
/// falls back to `cat /sys/class/leds/*/trigger` when the config has no
/// section for a LED yet (a stock router ships none).
class SystemLedService {
  const SystemLedService();

  /// The AX6600's three status LEDs. Sysfs names come from the device tree
  /// (`ipq6010-re-cs.dtsi`): GPIO 57 red, 58 green, 79 blue, all
  /// active-high. `uci.get system` returns no `led` sections on a stock
  /// box, so these are the baseline; whatever the config adds or overrides
  /// is merged on top.
  static const _athenaLeds = <RouterLed>[
    RouterLed(sysfs: 'red', labelKey: 'ledStatusRed'),
    RouterLed(sysfs: 'green', labelKey: 'ledStatusGreen'),
    RouterLed(sysfs: 'blue', labelKey: 'ledStatusBlue'),
  ];

  /// Reads the current LED state: device-tree baseline merged with the
  /// router's `system` config.
  Future<List<RouterLed>> read(IApiService api, RouterSession session) async {
    final leds = {for (final l in _athenaLeds) l.sysfs: l};
    final system = await uciConfigValues(api, session, 'system');
    for (final entry in system.entries) {
      final raw = entry.value;
      if (raw is! Map || raw['.type'] != 'led') continue;
      final sysfs = raw['sysfs']?.toString();
      if (sysfs == null || !leds.containsKey(sysfs)) continue;
      final base = leds[sysfs]!;
      leds[sysfs] = RouterLed(
        sysfs: sysfs,
        labelKey: base.labelKey,
        trigger: raw['trigger']?.toString() ?? base.trigger,
        brightness: int.tryParse(raw['brightness']?.toString() ?? '') ?? 255,
      );
    }
    return leds.values.toList();
  }

  /// Persists one LED's trigger and brightness as a `system` config `led`
  /// section, then commits. Reuses the section named `led_<sysfs>` so
  /// repeated edits update in place.
  Future<void> apply(
    IApiService api,
    RouterSession session, {
    required RouterLed led,
    BuildContext? context,
  }) async {
    final section = 'led_${led.sysfs}';
    // UCI's led sections are anonymous on stock OpenWrt; write a named one
    // and drop any other section for the same sysfs first, or the LED ends
    // up with two competing configs.
    final system = await uciConfigValues(api, session, 'system');
    for (final entry in system.entries) {
      final raw = entry.value;
      if (raw is! Map || raw['.type'] != 'led') continue;
      final name = raw['.name']?.toString();
      if (name == null || name == section) continue;
      if (raw['sysfs']?.toString() != led.sysfs) continue;
      await api.uciDelete(
        session.ipAddress,
        session.sysauth,
        session.useHttps,
        config: 'system',
        section: name,
        context: context,
      );
    }
    await api.uciSet(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
      config: 'system',
      section: section,
      values: {
        'name': 'status_${led.sysfs}',
        'sysfs': led.sysfs,
        'trigger': led.trigger,
        'brightness': '${led.brightness}',
      },
      context: context,
    );
    await api.uciCommit(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
      config: 'system',
      context: context,
    );
  }
}
