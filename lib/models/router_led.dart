import 'package:flutter/foundation.dart';

/// One LED as the kernel exposes it under `/sys/class/leds`, via LuCI's
/// `luci.getLEDs` RPC.
///
/// The name is not guessable from the device tree. Linux composes it from the
/// node's `color` and `function` properties (`red` + `status` -> `red:status`),
/// so anything that hard-codes the DTS node name addresses a device that does
/// not exist. `/etc/init.d/led` skips an unknown `sysfs` silently, which makes
/// that mistake look like "the setting saved but nothing happened".
@immutable
class RouterLedInfo {
  const RouterLedInfo({
    required this.sysfs,
    this.triggers = const ['none'],
    this.activeTrigger,
    this.brightness = 0,
    this.maxBrightness = 1,
  });

  /// The sysfs device name, and the value `config led` wants for its `sysfs`
  /// option.
  final String sysfs;

  /// Triggers this LED actually supports, straight from its `trigger` file.
  final List<String> triggers;

  /// The trigger currently active, from the `[bracketed]` entry.
  final String? activeTrigger;

  /// Current brightness, in this LED's own 0..[maxBrightness] scale.
  final int brightness;

  /// `1` for a plain GPIO LED — the leds-gpio driver hard-codes it, and
  /// anything non-zero is driven fully on. Only a driver that reports more
  /// supports dimming.
  final int maxBrightness;

  /// True when this LED can actually be dimmed, i.e. it is not a bare
  /// on/off GPIO.
  bool get dimmable => maxBrightness > 1;

  /// True when the LED is lit. Compared against the LED's own maximum, so a
  /// single-brightness LED reads correctly without special-casing it.
  bool get isOn => brightness > 0;

  /// The colour channel, parsed off the sysfs name (`red:status` -> `red`).
  String get color => sysfs.split(':').first;

  @override
  bool operator ==(Object other) =>
      other is RouterLedInfo &&
      other.sysfs == sysfs &&
      other.activeTrigger == activeTrigger &&
      other.brightness == brightness &&
      other.maxBrightness == maxBrightness &&
      listEquals(other.triggers, triggers);

  @override
  int get hashCode => Object.hash(
    sysfs,
    activeTrigger,
    brightness,
    maxBrightness,
    Object.hashAll(triggers),
  );
}
