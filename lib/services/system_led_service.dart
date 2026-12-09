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

/// Colour words Linux uses for a LED's `color` property. A LED named
/// `<colour>:<function>` is a lamp on the case; anything else (`mmc0::mmc0`,
/// `wan`, `usb1`) is an activity indicator bound to a device.
const ledColorNames = <String>{
  'red',
  'green',
  'blue',
  'white',
  'yellow',
  'amber',
  'orange',
  'purple',
  'violet',
  'pink',
  'cyan',
  'ir',
  'uv',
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

  /// The status LEDs worth showing in this card.
  ///
  /// `luci.getLEDs` returns every LED the kernel exposes, and this router also
  /// carries `mmc0::mmc0` — the eMMC activity light on the board, not on the
  /// case. Offering it beside red/green/blue reads like a fourth status lamp
  /// and lets the user switch off the disk activity indicator by accident.
  ///
  /// The test is the name's shape, not the trigger list: Linux names a LED on
  /// the case `<colour>:<function>` (`red:status`), and an activity indicator
  /// after its device (`mmc0::mmc0`). Waiting for a device-specific trigger
  /// would be more thorough but risks hiding a real status LED — the kernel
  /// offers `netdev` on plenty of case LEDs too.
  static bool isStatusLed(String sysfs) =>
      ledColorNames.contains(sysfs.split(':').first.toLowerCase()) &&
      sysfs.contains(':');

  static bool _isStatusLed(RouterLedInfo led) => isStatusLed(led.sysfs);

  /// Every LED the router exposes, keyed by sysfs name. Status LEDs only — see
  /// [_isStatusLed].
  Future<Map<String, RouterLedInfo>> read(
    IApiService api,
    RouterSession session,
  ) async {
    final all = await api.luciLeds(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
    );
    // A router that names its status LEDs nothing like `<colour>:<function>`
    // would come back empty; showing everything beats showing nothing.
    final status = {
      for (final entry in all.entries)
        if (_isStatusLed(entry.value)) entry.key: entry.value,
    };
    return status.isEmpty ? all : status;
  }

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
    final values = <String, Object>{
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

    // `uci.commit` is not in LuCI's ACL — the granted write methods are
    // add/apply/confirm/delete/order/rename/set, and a commit call is refused
    // with "not allowed". `uci.apply` is the granted equivalent: it commits
    // the staged `system` config. Rollback is off because a status LED cannot
    // cost the user their connection, so there is nothing to auto-revert.
    await api.uciApply(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
      rollback: false,
      timeoutSeconds: 0,
      context: context,
    );

    // `uci.apply` stages a rollback timer unless it is told not to; confirming
    // costs one call and makes the change permanent either way, so the LED
    // cannot quietly revert a minute later.
    try {
      await api.uciConfirm(
        session.ipAddress,
        session.sysauth,
        session.useHttps,
        context: context,
      );
    } on Object {
      // A router whose ACL also denies `uci.confirm` (or one that already
      // treated the apply as final) leaves the config written either way.
      // Failing the whole operation here would report a change that did
      // happen as broken.
    }

    // Applying only writes the file. Re-run the init script so the kernel
    // state matches: measured on the AX6600, `uci.apply` alone did NOT light
    // the LED.
    //
    // `file.exec` is the natural way to run a command, and rpcd's ACL even
    // reports access for it, but the call is refused with status 6 on this
    // build — rpcd-mod-file ships with `read`/`list` only. `rc.init` is the
    // granted way to run an init script action.
    await api.rcInit(
      session.ipAddress,
      session.sysauth,
      session.useHttps,
      name: 'led',
      action: 'restart',
      context: context,
    );

    return section;
  }
}
