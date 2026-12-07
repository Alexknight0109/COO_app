import 'dart:convert';

import 'package:ahu_dashboard/services/submeter_feed.dart';
import 'package:ahu_dashboard/widgets/submeter_bubble.dart';
import 'package:flutter_test/flutter_test.dart';

const _topic = 'selec/wifi-converter/78:21:84:6C:B4:08';

// Real messages from the meter (live set, then the counter set after a rotation).
const _live =
    '{"PacketID":268435470,"MACID":"78:21:84:6C:B4:08","SlaveName":"EM4M","SlaveID":1,"SlaveData":{"VLN1":238.99,"VLN2":0,"VLN3":0,"AVG_LN":79.66,"VLL12":238.99,"VLL23":0,"VLL31":238.99,"AVG_LL":159.29,"I1":0.0416,"I2":0,"I3":0,"AVG_A":0.0138,"KW1":0.004113,"KW2":0,"KW3":0,"KVAr1":0,"KVAr2":0,"KVAr3":0,"KVA1":0.009942,"KVA2":0,"KVA3":0,"Total_Kw":0.004113,"Total_KVAr":0,"Total_kVA":0.009942,"PF1":1,"PF2":1,"PF3":1,"Avg_PF":1,"HZ":49.9,"Net_Kwh(MAINS)":0.22,"Net_Kvrh(MAINS)":0,"Net_KVAh(MAINS)":0.51}}';
const _counters =
    '{"PacketID":268435457,"MACID":"78:21:84:6C:B4:08","SlaveName":"EM4M","SlaveID":1,"SlaveData":{"Net_Kwh(DG)":0,"Net_Kvrh(DG)":0,"Net_KVAh(DG)":0,"Max_DMD_KW":0.007426,"Max_DMD_KVAR":0.000014,"Max_DMD_KVA":0.011441,"Kwh1_Imp":0.22,"Kwh2_Imp":0,"Kwh3_Imp":0,"Kwh1_Exp":0,"Kwh2_Exp":0,"Kwh3_Exp":0,"Total_Kwh_Imp":0.22,"Total_Kwh_Exp":0,"KVArh1_Imp":0,"KVArh2_Imp":0,"KVArh3_Imp":0,"KVArh1_Exp":0,"KVArh2_Exp":0,"KVArh3_Exp":0,"Total_KVArh_Imp":0,"Total_KVArh_Exp":0,"KVAh_1":0.51,"KVAh_2":0,"KVAh_3":0}}';

void main() {
  test('real message parses into a reply the popup accepts', () {
    final feed = SubmeterFeed();
    expect(feed.hasMeter, isFalse);
    expect(feed.snapshot(), isNull);
    expect(feed.ingest(_topic, _live, source: 'local'), isTrue);
    expect(feed.hasMeter, isTrue);
    expect(feed.latestMac, '78:21:84:6C:B4:08');
    expect(feed.lastReadingAt, isNotNull);
    final json = feed.snapshot(full: true)!;
    // Survives a JSON round trip, like the website reply.
    final data = SubmeterData.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>)!;
    expect(data.assigned, isTrue);
    expect(data.live, isTrue);
    expect(data.value('VLN1'), 238.99);
    expect(data.value('VLN2'), 0);
    expect(data.filled, 32);
    expect(data.expected, 57);
    expect(data.catalogue.length, 57);
    expect(data.history.length, 1);
    expect(data.history.first.kw, closeTo(0.004113, 1e-9));
    expect(data.tariffRs, 13);
    expect(data.ductedFactor, 1.727);
    expect(data.savingsNote, contains('draws 1.73 times'));
    expect(data.savingsNote, contains('Rs 13 per unit'));
    // Direct (no round trip) also works.
    expect(SubmeterData.fromJson(json), isNotNull);
  });

  test('nulls do not overwrite stored values', () {
    final feed = SubmeterFeed();
    final t0 = DateTime.fromMillisecondsSinceEpoch(1000000);
    feed.ingest(_topic, _live, source: 'local', at: t0);
    final msg = jsonEncode({
      'MACID': '78:21:84:6C:B4:08',
      'SlaveData': {'VLN1': null, 'VLN2': '231.5', 'Total_Kw': null},
    });
    expect(feed.ingest(_topic, msg, source: 'local', at: t0.add(const Duration(seconds: 5))), isTrue);
    final values = (feed.snapshot()!['meter'] as Map)['values'] as Map;
    expect((values['VLN1'] as Map)['v'], 238.99);
    expect((values['VLN1'] as Map)['t'], 1000.0);
    expect((values['VLN2'] as Map)['v'], 231.5);
    // Total_Kw null: no history point added.
    expect(((feed.snapshot(full: true)!['meter'] as Map)['history'] as List).length, 1);
  });

  test('non-reading messages are ignored', () {
    final feed = SubmeterFeed();
    expect(feed.ingest(_topic, '{"Read Config":{"Poll":5}}', source: 'aws'), isFalse);
    expect(feed.ingest(_topic, '{"Configuration":"Successful"}', source: 'aws'), isFalse);
    expect(feed.ingest(_topic, 'Device ON', source: 'aws'), isFalse);
    expect(feed.ingest(_topic, '{"MACID":"AA","SlaveData":{"VLN1":null}}', source: 'aws'), isFalse);
    expect(feed.hasMeter, isFalse);
    expect(feed.snapshot(), isNull);
  });

  test('history caps at 720 points', () {
    final feed = SubmeterFeed();
    final t0 = DateTime.fromMillisecondsSinceEpoch(0);
    for (var i = 0; i < 800; i++) {
      final msg = jsonEncode({
        'MACID': 'AA:BB',
        'SlaveData': {'Total_Kw': i},
      });
      feed.ingest('selec/wifi-converter/AA:BB', msg, source: 'local', at: t0.add(Duration(seconds: 5 * i)));
    }
    final history = (feed.snapshot(full: true)!['meter'] as Map)['history'] as List;
    expect(history.length, 720);
    expect((history.last as List)[1], 799.0);
    expect((history.first as List)[1], 80.0);
  });

  test('counters in a second message raise filled', () {
    final feed = SubmeterFeed();
    feed.ingest(_topic, _live, source: 'local');
    expect((feed.snapshot()!['meter'] as Map)['filled'], 32);
    feed.ingest(_topic, _counters, source: 'local');
    expect((feed.snapshot()!['meter'] as Map)['filled'], 57);
    final data = SubmeterData.fromJson(feed.snapshot(full: true)!)!;
    expect(data.totalKwh, 0.22);
    expect(data.value('VLN1'), 238.99);
  });

  test('source label and MAC fallback from topic', () {
    final feed = SubmeterFeed();
    feed.ingest(_topic, _live, source: 'local');
    expect(feed.latestSource, 'local');
    expect(feed.snapshot()!['source'], 'local');
    feed.ingest('selec/wifi-converter/de:ad:be:ef', '{"SlaveData":{"VLN1":1}}', source: 'aws');
    expect(feed.latestSource, 'aws');
    expect(feed.latestMac, 'DE:AD:BE:EF');
    expect(feed.snapshot()!['source'], 'aws');
    expect(feed.snapshot()!['mac'], 'DE:AD:BE:EF');
  });
}
