import 'package:flutter/widgets.dart';

import 'package:luci_mobile/models/router_led.dart';
import 'package:luci_mobile/services/interfaces/api_service_interface.dart';
import 'package:luci_mobile/state/router_session.dart';
import 'package:luci_mobile/utils/uci_values.dart';

/// Only the triggers worth offering in the app. The router reports far more
/// (one per kernel driver); these are the ones that mean something for a
/// status LED, and each is offered only when the LED itself lists it.
const ledTriggerChoices = <String, String>{
  'none': 'ledTriggerNone',
  'default-on': 'ledTriggerDefaultOn',
  'heartbeat': 'ledTriggerHeartbeat',
  'timer': 'ledTriggerTimer',
};

/// A trigger the user picked for one LED, plus the brightness to go with it.
@immutable
class LedSetting {
  const LedSetting({required this.trigger, required this.brightness});

  final String trigger;

  /// In the LED's own 0..maxBrightness scale.
  final int brightness;

  @override
  bool operator ==(Object other) =>
      other is LedSetting &&
      other.trigger == trigger &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(trigger, brightness);
}

/// Reads and writes the router's status LEDs.
///
/// Two systems have to agree, and getting either wrong looks like "nothing
/// happened" rather than an error:
///
/// * The `sysfs` name must be the one the kernel registered — `red:status`,
///   not the device-tree node name `red`. It comes from `luci.getLEDs`.
/// * Persisting is `/etc/config/system` `led` sections, the same place LuCI's
///   own LED page writes. A new section needs `uci add`; `uci set` alone
///   returns NOT_FOUND because it only edits what already exists.
///
/// Committing UCI is not enough on its own: `/etc/init.d/led` has no
/// `procd_add_reload_trigger`, so nothing re-reads the config until it is
/// restarted explicitly.
class SystemLedService {
  const SystemLedService();

  /// The `system` section name a sysfs LED persists as. Named (not anonymous)
  /// so repeated edits update in place. The colour separator is not legal in
  /// a UCI section name, so `red:status` becomes `led_red_status`.
  static String sectionFor(String sysfs) =>
      'led_${sysfs.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}';

  /// Every LED the router exposes, keyed by sysfs name.
  Future<Map<String, RouterLedInfo>> read(
    IApiService api,
    RouterSession session,
  ) => api.luciLeds(session.ipAddress, session.sysauth, session.useHttps);

  /// Persists one LED's trigger and brightness, then restarts the LED service
  /// so the change reaches the hardware.
  ///
  /// Returns the section name written, for the caller's error message.
  Future<String> apply(
    IApiService api,
    RouterSession session, {
    required RouterLedInfo led,
    required LedSetting setting,
    BuildContext? context,
  }) async {
    final section = sectionFor(led.sysfs);
    final values = <String, dynamic>{
      'name': led.sysfs,
      'sysfs': led.sysfs,
      'trigger': setting.trigger,
      // Stored in the LED's own scale: the init script rescales a UCI
      // brightness against max_brightness, so 255 on a 0..1 LED still means
      // "on". Clamping keeps the config honest about what the hardware can do.
      'brightness': setting.brightness.clamp(0, led.maxBrightness).toString(),
      // An `led` section without `default` starts dark, which is what a
      // trigger of `none` with no brightness should mean.
      'default': setting.trigger == 'none' && setting.brightness > 0
          ? '1'
          : '0',
    };

    // Drop any other section already claiming this sysfs, or the LED ends up
    // with two competing configs and the later one wins arbitrarily.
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

    // `uci set` cannot create a section - rpcd answers NOT_FOUND - so the
    // first write has to go through `uci add`.
    if (system.containsKey(section)) {
      await api.uciSet(
        session.ipAddress,
        session.sysauth,
        session.useHttps,
        config: 'system',
        section: section,
        values: values,
        context: context,
      );
    } else {
      await api.uciAdd(
        session.ipAddress,
        session.sysauth,
        session.useHttps,
        config: 'system',
        type: 'led',
        name: section,
        values: values,
        context: context,
      );
    }

    await api.uciCommit(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
      config: 'system',
      context: context,
    );

    // Commit only writes the file. `/etc/init.d/led` registers no reload
    // trigger, so without this restart the hardware keeps its old state and
    // the change looks like it was ignored.
    await api.systemExec(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
      command: '/etc/init.d/led',
      params: const ['restart'],
      context: context,
    );

    return section;
  }
}
