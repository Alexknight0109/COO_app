import 'dart:convert';

/// One parameter of the Selec EM4M: name sent by the meter, Modbus input
/// register, label, unit, group. Same order as PARAMS in the website's
/// submeter.py (the first 32 are the live set, the rest are read by rotation).
const List<(String, int, String, String, String)> submeterParams = [
  ('VLN1', 30000, 'Voltage R-N', 'V', 'Voltage'),
  ('VLN2', 30002, 'Voltage Y-N', 'V', 'Voltage'),
  ('VLN3', 30004, 'Voltage B-N', 'V', 'Voltage'),
  ('AVG_LN', 30006, 'Average voltage, line to neutral', 'V', 'Voltage'),
  ('VLL12', 30008, 'Voltage R-Y', 'V', 'Voltage'),
  ('VLL23', 30010, 'Voltage Y-B', 'V', 'Voltage'),
  ('VLL31', 30012, 'Voltage B-R', 'V', 'Voltage'),
  ('AVG_LL', 30014, 'Average voltage, line to line', 'V', 'Voltage'),
  ('I1', 30016, 'Current R', 'A', 'Current'),
  ('I2', 30018, 'Current Y', 'A', 'Current'),
  ('I3', 30020, 'Current B', 'A', 'Current'),
  ('AVG_A', 30022, 'Average current', 'A', 'Current'),
  ('KW1', 30024, 'Active power R', 'kW', 'Power'),
  ('KW2', 30026, 'Active power Y', 'kW', 'Power'),
  ('KW3', 30028, 'Active power B', 'kW', 'Power'),
  ('KVAr1', 30030, 'Reactive power R', 'kVAr', 'Power'),
  ('KVAr2', 30032, 'Reactive power Y', 'kVAr', 'Power'),
  ('KVAr3', 30034, 'Reactive power B', 'kVAr', 'Power'),
  ('KVA1', 30036, 'Apparent power R', 'kVA', 'Power'),
  ('KVA2', 30038, 'Apparent power Y', 'kVA', 'Power'),
  ('KVA3', 30040, 'Apparent power B', 'kVA', 'Power'),
  ('Total_Kw', 30042, 'Total active power', 'kW', 'Power'),
  ('Total_KVAr', 30044, 'Total reactive power', 'kVAr', 'Power'),
  ('Total_kVA', 30046, 'Total apparent power', 'kVA', 'Power'),
  ('PF1', 30048, 'Power factor R', '', 'Power factor and frequency'),
  ('PF2', 30050, 'Power factor Y', '', 'Power factor and frequency'),
  ('PF3', 30052, 'Power factor B', '', 'Power factor and frequency'),
  ('Avg_PF', 30054, 'Average power factor', '', 'Power factor and frequency'),
  ('HZ', 30056, 'Frequency', 'Hz', 'Power factor and frequency'),
  ('Net_Kwh(MAINS)', 30058, 'Net active energy, mains', 'kWh', 'Energy, mains and generator'),
  ('Net_Kvrh(MAINS)', 30060, 'Net reactive energy, mains', 'kVArh', 'Energy, mains and generator'),
  ('Net_KVAh(MAINS)', 30062, 'Net apparent energy, mains', 'kVAh', 'Energy, mains and generator'),
  // ---- values below are beyond the first 32 (config rotation) ----
  ('Net_Kwh(DG)', 30064, 'Net active energy, generator', 'kWh', 'Energy, mains and generator'),
  ('Net_Kvrh(DG)', 30066, 'Net reactive energy, generator', 'kVArh', 'Energy, mains and generator'),
  ('Net_KVAh(DG)', 30068, 'Net apparent energy, generator', 'kVAh', 'Energy, mains and generator'),
  ('Max_DMD_KW', 30070, 'Maximum demand, active', 'kW', 'Maximum demand'),
  ('Max_DMD_KVAR', 30072, 'Maximum demand, reactive', 'kVAr', 'Maximum demand'),
  ('Max_DMD_KVA', 30074, 'Maximum demand, apparent', 'kVA', 'Maximum demand'),
  ('Kwh1_Imp', 30076, 'Active energy imported R', 'kWh', 'Active energy'),
  ('Kwh2_Imp', 30078, 'Active energy imported Y', 'kWh', 'Active energy'),
  ('Kwh3_Imp', 30080, 'Active energy imported B', 'kWh', 'Active energy'),
  ('Kwh1_Exp', 30082, 'Active energy exported R', 'kWh', 'Active energy'),
  ('Kwh2_Exp', 30084, 'Active energy exported Y', 'kWh', 'Active energy'),
  ('Kwh3_Exp', 30086, 'Active energy exported B', 'kWh', 'Active energy'),
  ('Total_Kwh_Imp', 30088, 'Total active energy imported', 'kWh', 'Active energy'),
  ('Total_Kwh_Exp', 30090, 'Total active energy exported', 'kWh', 'Active energy'),
  ('KVArh1_Imp', 30092, 'Reactive energy imported R', 'kVArh', 'Reactive and apparent energy'),
  ('KVArh2_Imp', 30094, 'Reactive energy imported Y', 'kVArh', 'Reactive and apparent energy'),
  ('KVArh3_Imp', 30096, 'Reactive energy imported B', 'kVArh', 'Reactive and apparent energy'),
  ('KVArh1_Exp', 30098, 'Reactive energy exported R', 'kVArh', 'Reactive and apparent energy'),
  ('KVArh2_Exp', 30100, 'Reactive energy exported Y', 'kVArh', 'Reactive and apparent energy'),
  ('KVArh3_Exp', 30102, 'Reactive energy exported B', 'kVArh', 'Reactive and apparent energy'),
  ('Total_KVArh_Imp', 30104, 'Total reactive energy imported', 'kVArh', 'Reactive and apparent energy'),
  ('Total_KVArh_Exp', 30106, 'Total reactive energy exported', 'kVArh', 'Reactive and apparent energy'),
  ('KVAh_1', 30108, 'Apparent energy R', 'kVAh', 'Reactive and apparent energy'),
  ('KVAh_2', 30110, 'Apparent energy Y', 'kVAh', 'Reactive and apparent energy'),
  ('KVAh_3', 30112, 'Apparent energy B', 'kVAh', 'Reactive and apparent energy'),
];

/// Number of parameters the meter sends per configuration.
const int submeterLiveCount = 32;

/// Seconds without a reading before a meter shows offline.
const double submeterOnlineAfter = 60;

/// One hour of total load at one reading every 5 s.
const int submeterHistoryPoints = 720;

/// Speculative-saving basis, same defaults as the website (savings_basis()).
const double submeterTariffRs = 13;
const double submeterDuctedFactor = 1.727;

final Set<String> _known = {for (final p in submeterParams) p.$1};

String _pyG(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

Map<String, dynamic> submeterSavingsBasis() => {
      'tariff_rs': submeterTariffRs,
      'ducted_factor': submeterDuctedFactor,
      'note': 'These savings are speculative. They assume a conventional ducted AHU of the same '
          'cooling capacity draws ${submeterDuctedFactor.toStringAsFixed(2)} times the power for the same running hours (ALMED\'s '
          'worked example: 8 TR at 0.8 kW per TR, a 5 kW blower motor against a 200 W fan) '
          'and electricity at Rs ${_pyG(submeterTariffRs)} per unit. This is not a measured comparison.',
    };

List<Map<String, dynamic>> submeterCatalogue() => [
      for (var i = 0; i < submeterParams.length; i++)
        {
          'name': submeterParams[i].$1,
          'register': submeterParams[i].$2,
          'label': submeterParams[i].$3,
          'unit': submeterParams[i].$4,
          'group': submeterParams[i].$5,
          'set': i < submeterLiveCount ? 'live' : 'counters',
        }
    ];

class _Meter {
  _Meter(this.mac, this.topic);
  final String mac;
  final String topic;
  String name = 'EM4M';
  Object? slaveId;
  final Map<String, Map<String, dynamic>> values = {};
  final Map<String, Map<String, dynamic>> errors = {};
  final Map<String, Map<String, dynamic>> extra = {};
  final List<List<double>> history = [];
  double? lastReading;
  int packets = 0;
  String? source;
}

/// Builds the sub-meter picture from raw meter messages heard on MQTT.
class SubmeterFeed {
  final Map<String, _Meter> _meters = {};
  String? _latestMac;

  static double _epoch(DateTime t) => t.millisecondsSinceEpoch / 1000;

  /// A number from int, double or numeric string; null for anything else.
  static double? _num(Object? v) {
    if (v is bool || v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  /// [source] is a short label of where the message came from: 'local' or 'aws'.
  /// Returns true when the message was a meter reading and was stored.
  bool ingest(String topic, String payload, {required String source, DateTime? at}) {
    Object? data;
    try {
      data = jsonDecode(payload);
    } catch (_) {
      return false; // plain-text status line, for example "Device ON"
    }
    if (data is! Map) return false;
    final readings = data['SlaveData'];
    if (readings is! Map) return false; // config echo or status message
    final macRaw = data['MACID'] ?? data['MAC_ID'] ?? topic.split('/').last;
    final mac = '$macRaw'.toUpperCase();
    if (mac.isEmpty) return false;
    final now = _epoch(at ?? DateTime.now());

    final m = _meters[mac] ?? _Meter(mac, topic);
    var got = 0;
    readings.forEach((key, value) {
      final k = '$key';
      if (value == null || value is bool) return; // null = register not read this time
      final v = _num(value);
      if (v != null) {
        (_known.contains(k) ? m.values : m.extra)[k] = {'v': v, 't': now};
        m.errors.remove(k);
        got++;
      } else {
        final text = '$value';
        m.errors[k] = {'v': text.length > 80 ? text.substring(0, 80) : text, 't': now};
      }
    });
    if (got == 0) return false; // nothing readable: a new meter is not recorded
    _meters[mac] = m;
    final slaveName = data['SlaveName'];
    if (slaveName != null && '$slaveName'.isNotEmpty) m.name = '$slaveName';
    if (data.containsKey('SlaveID')) m.slaveId = data['SlaveID'];
    m.packets++;
    m.lastReading = now;
    m.source = source;
    final total = _num(readings['Total_Kw']);
    if (total != null) {
      m.history.add([(now * 10).roundToDouble() / 10, total]);
      if (m.history.length > submeterHistoryPoints) {
        m.history.removeRange(0, m.history.length - submeterHistoryPoints);
      }
    }
    _latestMac = mac;
    return true;
  }

  /// True once any meter reading has been stored.
  bool get hasMeter => _latestMac != null;

  /// MAC of the meter heard most recently, or null.
  String? get latestMac => _latestMac;

  /// Where the most recent reading came from ('local' or 'aws'), or null.
  String? get latestSource => _meters[_latestMac]?.source;

  /// Seconds-since-epoch time of the most recent reading, or null.
  double? get lastReadingAt => _meters[_latestMac]?.lastReading;

  /// A map shaped exactly like the website's `GET /api/device/<id>/submeter` reply
  /// for the meter heard most recently (success true, assigned true), plus an
  /// extra top-level key 'source' (latestSource). With full=true include
  /// meter.history and catalogue. Null when no meter has been heard.
  Map<String, dynamic>? snapshot({bool full = false, DateTime? now}) {
    final m = _meters[_latestMac];
    if (m == null) return null;
    final t = _epoch(now ?? DateTime.now());
    final meter = <String, dynamic>{
      'id': m.mac,
      'mac': m.mac,
      'name': m.name,
      'slave_id': m.slaveId,
      'topic': m.topic,
      'now': t,
      'last_reading': m.lastReading,
      'online': m.lastReading != null && t - m.lastReading! < submeterOnlineAfter,
      'packets': m.packets,
      'values': {for (final e in m.values.entries) e.key: Map<String, dynamic>.of(e.value)},
      'errors': {for (final e in m.errors.entries) e.key: Map<String, dynamic>.of(e.value)},
      'extra': {for (final e in m.extra.entries) e.key: Map<String, dynamic>.of(e.value)},
      'filled': m.values.length,
      'expected': submeterParams.length,
      'device_id': null,
    };
    if (full) meter['history'] = [for (final p in m.history) List<double>.of(p)];
    final out = <String, dynamic>{
      'success': true,
      'assigned': true,
      'mac': m.mac,
      'meter': meter,
      'now': t,
      'savings': submeterSavingsBasis(),
      'source': m.source,
    };
    if (full) out['catalogue'] = submeterCatalogue();
    return out;
  }
}
