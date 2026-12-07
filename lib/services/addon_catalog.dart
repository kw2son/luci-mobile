import 'package:luci_mobile/models/addon_spec.dart';
import 'package:luci_mobile/models/router_capabilities.dart';

/// The add-ons the app knows how to configure.
///
/// Each spec is hand-written rather than derived from the config: the
/// generic UCI editor was ruled out, and only a curated field list can say
/// "Download speed (kbit/s)" instead of `download`, or know that
/// `qdisc` has three answers worth offering.
class AddonCatalog {
  const AddonCatalog._();

  static const sqm = AddonSpec(
    addon: Addon.sqm,
    config: 'sqm',
    sectionType: 'queue',
    titleKey: 'addonSqm',
    subtitleKey: 'addonSqmSubtitle',
    singleSection: false,
    nameOption: 'interface',
    fields: [
      AddonSwitch('enabled', labelKey: 'addonEnabled'),
      AddonNumber(
        'download',
        labelKey: 'addonDownload',
        helpKey: 'addonRateHelp',
        suffix: 'kbit/s',
        max: 10000000,
      ),
      AddonNumber(
        'upload',
        labelKey: 'addonUpload',
        helpKey: 'addonRateHelp',
        suffix: 'kbit/s',
        max: 10000000,
      ),
      AddonChoice(
        'qdisc',
        labelKey: 'addonQdisc',
        helpKey: 'addonQdiscHelp',
        values: ['cake', 'fq_codel', 'codel'],
      ),
      AddonChoice(
        'script',
        labelKey: 'addonSqmScript',
        values: ['piece_of_cake.qos', 'layer_cake.qos', 'simple.qos'],
      ),
    ],
  );

  static const adblock = AddonSpec(
    addon: Addon.adblock,
    config: 'adblock',
    sectionType: 'adblock',
    titleKey: 'addonAdblock',
    subtitleKey: 'addonAdblockSubtitle',
    fields: [
      AddonSwitch('adb_enabled', labelKey: 'addonEnabled'),
      AddonSwitch(
        'adb_safesearch',
        labelKey: 'addonSafeSearch',
        helpKey: 'addonSafeSearchHelp',
      ),
      AddonSwitch(
        'adb_dnsforce',
        labelKey: 'addonForceDns',
        helpKey: 'addonForceDnsHelp',
      ),
      AddonMultiChoice(
        'adb_feed',
        labelKey: 'addonBlocklists',
        helpKey: 'addonBlocklistsHelp',
        // The feeds shipped in adblock's default `adb_feed` set plus the
        // most-recommended extras. A full list would be hundreds of rows.
        values: [
          'adguard',
          'adguard_tracking',
          'certpl',
          'disconnect',
          'easylist',
          'easyprivacy',
          'hagezi_light',
          'hagezi_pro',
          'oisd_big',
          'oisd_small',
          'stevenblack',
          'yoyo',
        ],
      ),
    ],
  );

  static const upnp = AddonSpec(
    addon: Addon.upnp,
    config: 'upnpd',
    sectionType: 'upnpd',
    titleKey: 'addonUpnp',
    subtitleKey: 'addonUpnpSubtitle',
    fields: [
      AddonSwitch('enabled', labelKey: 'addonEnabled'),
      AddonSwitch('enable_upnp', labelKey: 'addonUpnpIgd'),
      AddonSwitch('enable_natpmp', labelKey: 'addonNatPmp'),
      AddonSwitch(
        'secure_mode',
        labelKey: 'addonSecureMode',
        helpKey: 'addonSecureModeHelp',
      ),
    ],
  );

  static const ddns = AddonSpec(
    addon: Addon.ddns,
    config: 'ddns',
    sectionType: 'service',
    titleKey: 'addonDdns',
    subtitleKey: 'addonDdnsSubtitle',
    singleSection: false,
    nameOption: 'domain',
    fields: [
      AddonSwitch('enabled', labelKey: 'addonEnabled'),
      AddonText('domain', labelKey: 'addonDomain'),
      AddonText('lookup_host', labelKey: 'addonLookupHost'),
      AddonText('service_name', labelKey: 'addonProvider'),
      AddonText('username', labelKey: 'addonUsername'),
      AddonText('password', labelKey: 'addonPassword', obscure: true),
    ],
  );

  /// JDCloud AX6600 (Athena / RE-CS-02) front LED matrix and side ambient
  /// LEDs, controlled by the `athena-led` daemon. Every field lives on the
  /// single `config` section; the init script registers a procd reload
  /// trigger on `athena_led`, so a committed change restarts the daemon by
  /// itself — the app never has to poke the service.
  static const athenaLed = AddonSpec(
    addon: Addon.athenaLed,
    config: 'athena_led',
    sectionType: 'athena_led',
    titleKey: 'addonAthenaLed',
    subtitleKey: 'addonAthenaLedSubtitle',
    fields: [
      AddonSwitch('enable', labelKey: 'addonAthenaLedScreen'),
      AddonChoice(
        'lightLevel',
        labelKey: 'addonAthenaLedBrightness',
        values: ['0', '1', '2', '3', '4', '5', '6', '7'],
      ),
      AddonMultiValue(
        'status',
        labelKey: 'addonAthenaLedSideLeds',
        helpKey: 'addonAthenaLedSideLedsHelp',
        values: ['time', 'medal', 'upload', 'download'],
      ),
      AddonMultiValue(
        'option',
        labelKey: 'addonAthenaLedDisplay',
        helpKey: 'addonAthenaLedDisplayHelp',
        values: ['date', 'time', 'timeBlink', 'temp', 'string', 'getByUrl'],
      ),
      // Web UI parity: the daemon's remaining three knobs. `value` feeds
      // the `string` display mode, `url` feeds `getByUrl`, `tempFlag`
      // selects which thermal zones `temp` shows. They are always visible
      // (matching the LuCI form) and only take effect when their mode is
      // ticked above — the daemon reads the whole section every restart.
      AddonText(
        'value',
        labelKey: 'addonAthenaLedCustomValue',
        helpKey: 'addonAthenaLedCustomValueHelp',
      ),
      AddonText(
        'url',
        labelKey: 'addonAthenaLedApiUrl',
        helpKey: 'addonAthenaLedApiUrlHelp',
      ),
      AddonMultiValue(
        'tempFlag',
        labelKey: 'addonAthenaLedTempFlag',
        helpKey: 'addonAthenaLedTempFlagHelp',
        values: ['0', '1', '2', '3', '4', '5', '6'],
        names: {
          '0': 'addonAthenaLedTempNssTop',
          '1': 'addonAthenaLedTempNss',
          '2': 'addonAthenaLedTempPhyA0',
          '3': 'addonAthenaLedTempPhyA1',
          '4': 'addonAthenaLedTempCpu',
          '5': 'addonAthenaLedTempLpass',
          '6': 'addonAthenaLedTempDdrss',
        },
      ),
      AddonNumber(
        'seconds',
        labelKey: 'addonAthenaLedCarousel',
        helpKey: 'addonAthenaLedCarouselHelp',
        min: 1,
        max: 3600,
        suffix: 's',
      ),
    ],
  );

  static const all = [sqm, adblock, upnp, ddns, athenaLed];

  static AddonSpec? of(Addon addon) {
    for (final spec in all) {
      if (spec.addon == addon) return spec;
    }
    return null;
  }

  /// The capability that gates [addon].
  static RouterFeature feature(Addon addon) => switch (addon) {
    Addon.sqm => RouterFeature.sqm,
    Addon.adblock => RouterFeature.adblock,
    Addon.upnp => RouterFeature.upnp,
    Addon.ddns => RouterFeature.ddns,
    Addon.athenaLed => RouterFeature.athenaLed,
    Addon.nlbwmon => RouterFeature.trafficAccounting,
  };
}
