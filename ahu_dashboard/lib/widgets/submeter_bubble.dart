import 'dart:async';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

/// One reading of the energy sub-meter linked to an AHU, as the server sends it
/// (`GET /api/device/<id>/submeter`). The link itself is made on the website's
/// Sub-meter page.
class SubmeterData {
  SubmeterData._(this.assigned, this.mac, this.name, this.lastReading, this.serverNow,
      this.filled, this.expected, this.values, this.history, this.catalogue,
      {this.tariffRs = 13, this.ductedFactor = 1.727, this.savingsNote = '', this.source = 'web'})
      : fetchedAt = DateTime.now();

  final bool assigned;
  final String mac;
  final String name;
  final double? lastReading;
  final double serverNow;
  final int filled;
  final int expected;

  /// Meter's own parameter name -> (value, time it was read, seconds).
  final Map<String, ({double v, double t})> values;

  /// Total load over the last hour: (time in seconds, kW). Only in a full reading.
  final List<({double t, double kw})> history;

  /// Every parameter the meter has, in display order. Only in a full reading.
  final List<({String name, String label, String unit, String group, int register})> catalogue;
  final DateTime fetchedAt;

  /// Basis of the speculative saving against a conventional ducted AHU, set on the server.
  final double tariffRs;
  final double ductedFactor;
  final String savingsNote;

  /// Where the reading came from: 'local' (the panel's own broker, meter on the same
  /// network), 'aws' (the panel's direct link to AWS) or 'web' (the website's API).
  final String source;

  String get sourceLabel => switch (source) {
        'local' => 'direct, same network',
        'aws' => 'via AWS',
        _ => 'via website',
      };

  /// Energy this AHU has used since the meter was installed, kWh.
  double? get totalKwh => value('Total_Kwh_Imp') ?? value('Net_Kwh(MAINS)');

  /// Energy and average load over the last hour from the load history; stretches
  /// with no readings (over 45 s) are left out.
  ({double kwh, double avgKw})? get lastHour {
    final start = now - 3600;
    final pts = history.where((p) => p.t >= start && p.kw.isFinite).toList();
    if (pts.length < 2) return null;
    double area = 0, covered = 0;
    for (var i = 1; i < pts.length; i++) {
      final dt = pts[i].t - pts[i - 1].t;
      if (dt <= 45) {
        area += (pts[i].kw + pts[i - 1].kw) / 2 * dt;
        covered += dt;
      }
    }
    return (kwh: area / 3600, avgKw: covered > 0 ? area / covered : pts.last.kw);
  }

  static SubmeterData? fromJson(Map<String, dynamic> json) {
    if (json['success'] != true) return null;
    if (json['assigned'] != true) {
      return SubmeterData._(false, '', '', null, 0, 0, 0, const {}, const [], const []);
    }
    final meter = (json['meter'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final values = <String, ({double v, double t})>{};
    ((meter['values'] as Map?) ?? const {}).forEach((key, raw) {
      if (raw is Map && raw['v'] is num) {
        values['$key'] = (v: (raw['v'] as num).toDouble(), t: (raw['t'] as num?)?.toDouble() ?? 0);
      }
    });
    final history = <({double t, double kw})>[];
    for (final p in (meter['history'] as List?) ?? const []) {
      if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
        history.add((t: (p[0] as num).toDouble(), kw: (p[1] as num).toDouble()));
      }
    }
    final catalogue = <({String name, String label, String unit, String group, int register})>[];
    for (final p in (json['catalogue'] as List?) ?? const []) {
      if (p is Map) {
        catalogue.add((
          name: '${p['name']}',
          label: '${p['label']}',
          unit: '${p['unit'] ?? ''}',
          group: '${p['group'] ?? ''}',
          register: (p['register'] as num?)?.toInt() ?? 0,
        ));
      }
    }
    return SubmeterData._(
      true,
      '${json['mac'] ?? meter['mac'] ?? ''}',
      '${meter['name'] ?? 'EM4M'}',
      (meter['last_reading'] as num?)?.toDouble(),
      (json['now'] as num?)?.toDouble() ?? DateTime.now().millisecondsSinceEpoch / 1000,
      (meter['filled'] as num?)?.toInt() ?? values.length,
      (meter['expected'] as num?)?.toInt() ?? 57,
      values,
      history,
      catalogue,
      tariffRs: ((json['savings'] as Map?)?['tariff_rs'] as num?)?.toDouble() ?? 13,
      ductedFactor: ((json['savings'] as Map?)?['ducted_factor'] as num?)?.toDouble() ?? 1.727,
      savingsNote: '${(json['savings'] as Map?)?['note'] ?? 'These savings are speculative.'}',
      source: '${json['source'] ?? 'web'}',
    );
  }

  /// The server's clock now, carried forward from when this reading arrived.
  double get now => serverNow + DateTime.now().difference(fetchedAt).inMilliseconds / 1000;
  bool get live => lastReading != null && now - lastReading! < 60;
  double? value(String key) => values[key]?.v;

  double? highest(List<String> keys) {
    double? best;
    for (final k in keys) {
      final v = value(k);
      if (v != null && (best == null || v > best)) best = v;
    }
    return best;
  }

  String age(double? t) {
    if (t == null || t == 0) return 'never';
    final s = math.max(0, now - t);
    if (s < 90) return '${s.round()} s ago';
    if (s < 5400) return '${(s / 60).round()} min ago';
    if (s < 172800) return '${(s / 3600).round()} h ago';
    return '${(s / 86400).round()} days ago';
  }
}

/// Whole-number figure in the unit that keeps it readable: 0.042 A -> 42 mA, 3.2 kW -> 3 kW.
({String value, String unit}) submeterWhole(double? v, String big, String small) {
  if (v == null) return (value: '-', unit: '');
  return v.abs() < 1
      ? (value: (v * 1000).round().toString(), unit: small)
      : (value: v.round().toString(), unit: big);
}

String _grouped(num v) {
  // Indian digit grouping: 5,46,419
  final digits = v.round().abs().toString();
  if (digits.length <= 3) return '${v < 0 ? '-' : ''}$digits';
  final head = digits.substring(0, digits.length - 3), tail = digits.substring(digits.length - 3);
  final parts = <String>[];
  for (var i = head.length; i > 0; i -= 2) {
    parts.insert(0, head.substring(math.max(0, i - 2), i));
  }
  return '${v < 0 ? '-' : ''}${parts.join(',')},$tail';
}

String submeterRupees(double? v) => v == null ? '-' : '₹ ${v < 100 ? v.toStringAsFixed(2) : _grouped(v)}';
String _energyText(double? kwh) => kwh == null
    ? '-'
    : kwh < 1
        ? '${(kwh * 1000).toStringAsFixed(kwh * 1000 < 10 ? 2 : 0)} Wh'
        : kwh < 100
            ? '${kwh.toStringAsFixed(2)} kWh'
            : '${_grouped(kwh)} kWh';
String _powerText(double? kw) => kw == null
    ? '-'
    : kw < 1
        ? '${(kw * 1000).toStringAsFixed(kw * 1000 < 10 ? 2 : 0)} W'
        : '${kw.toStringAsFixed(2)} kW';

String _fixed(double? v, int decimals) => v == null ? '-' : v.toStringAsFixed(decimals);

const _decimals = {'V': 1, 'A': 3, 'kW': 3, 'kVAr': 3, 'kVA': 3, 'Hz': 2, 'kWh': 2, 'kVArh': 2, 'kVAh': 2, '': 3};
const _phaseColors = [Color(0xFFEF4444), Color(0xFFFACC15), Color(0xFF3B82F6)];
const _average = Color(0xFF22D3EE);

/// Round bolt button for the AHU screen. Shows only when a sub-meter is linked to
/// this AHU; opens the sub-meter sheet. Takes no room when there is no meter.
/// Fetches the sub-meter reply for one AHU; [full] adds history and catalogue.
typedef SubmeterFetch = Future<Map<String, dynamic>?> Function({bool full});

class SubmeterBubble extends StatefulWidget {
  const SubmeterBubble({super.key, required this.fetch, this.size = 48});
  final SubmeterFetch fetch;
  final double size;

  @override
  State<SubmeterBubble> createState() => _SubmeterBubbleState();
}

class _SubmeterBubbleState extends State<SubmeterBubble> {
  Timer? _timer;
  SubmeterData? _data;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final json = await widget.fetch(full: false);
    final data = json == null ? null : SubmeterData.fromJson(json);
    if (mounted && data != null) setState(() => _data = data);
  }

  void _open() {
    showDialog<void>(
      context: context,
      builder: (_) => SubmeterSheet(fetch: widget.fetch, initial: _data),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null || !data.assigned) return const SizedBox.shrink();
    final size = widget.size;
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        label: 'Sub-meter readings',
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: primary.withOpacity(0.14),
              shape: CircleBorder(side: BorderSide(color: primary.withOpacity(0.55), width: 1.5)),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _open,
                child: SizedBox(
                  width: size,
                  height: size,
                  child: Icon(Icons.bolt_rounded, color: primary, size: size * 0.55),
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: data.live ? AppTheme.success : Colors.grey,
                  shape: BoxShape.circle,
                  border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sub-meter sheet: Basic is six whole-number figures, Advanced is every figure.
class SubmeterSheet extends StatefulWidget {
  const SubmeterSheet({super.key, required this.fetch, this.initial});
  final SubmeterFetch fetch;
  final SubmeterData? initial;

  @override
  State<SubmeterSheet> createState() => _SubmeterSheetState();
}

class _SubmeterSheetState extends State<SubmeterSheet> {
  static const _prefKey = 'submeter_view';
  Timer? _poll;
  Timer? _tick;
  SubmeterData? _data;
  bool _advanced = false;
  bool _showAll = false;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _data = widget.initial;
    SharedPreferences.getInstance().then((prefs) {
      if (mounted && prefs.getString(_prefKey) == 'advanced') setState(() => _advanced = true);
    });
    _load();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {}); // keeps "12 s ago" moving
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final json = await widget.fetch(full: true);
    final data = json == null ? null : SubmeterData.fromJson(json);
    if (!mounted || data == null) return;
    if (!data.assigned) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _data = data);
  }

  void _setMode(bool advanced) {
    setState(() => _advanced = advanced);
    SharedPreferences.getInstance().then((prefs) => prefs.setString(_prefKey, advanced ? 'advanced' : 'basic'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final muted = theme.textTheme.bodySmall?.color?.withOpacity(0.7) ?? Colors.grey;
    final data = _data;
    // A centred panel sized for the Radxa's 1024 x 600 touch screen.
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(22),
          border: Border(top: BorderSide(color: primary, width: 3)),
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: primary.withOpacity(0.16),
                  child: Icon(Icons.bolt_rounded, color: primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sub-meter', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                      if (data != null)
                        Text('${data.name} · ${data.mac}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (data == null)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else ...[
              _StatusLine(data: data, muted: muted),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(0, 48)), // a finger-sized target
                  foregroundColor: WidgetStateProperty.resolveWith((states) =>
                      states.contains(WidgetState.selected) ? Colors.white : theme.colorScheme.onSurface),
                  backgroundColor: WidgetStateProperty.resolveWith((states) =>
                      states.contains(WidgetState.selected) ? primary : Colors.transparent),
                ),
                // Label colours are set here because the app theme's button text colour
                // would otherwise make the unselected label vanish in the light theme.
                segments: [
                  for (final (value, label) in const [(false, 'Basic'), (true, 'Advanced')])
                    ButtonSegment(
                      value: value,
                      label: Text(label,
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _advanced == value ? Colors.white : theme.textTheme.bodyMedium?.color)),
                    ),
                ],
                selected: {_advanced},
                onSelectionChanged: (s) => _setMode(s.first),
              ),
              const SizedBox(height: 16),
              if (!_advanced) _Basic(data: data, muted: muted) else ..._advancedView(context, data, muted),
            ],
          ],
        ),
      ),
      ),
    );
  }

  List<Widget> _advancedView(BuildContext context, SubmeterData d, Color muted) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final border = theme.dividerColor.withOpacity(0.18);
    Widget heading(String text, [String hint = '']) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Row(
            children: [
              Flexible(
                flex: 3,
                child: Text(text.toUpperCase(),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: muted)),
              ),
              if (hint.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Text(hint,
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: muted)),
                ),
              ],
            ],
          ),
        );
    Widget framed(Widget child) => Container(
          decoration: BoxDecoration(border: Border.all(color: border), borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: child,
        );
    const figures = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

    final kpis = [
      ('Total load', _fixed(d.value('Total_Kw'), 3), 'kW', primary),
      ('Highest phase voltage', _fixed(d.highest(const ['VLN1', 'VLN2', 'VLN3']), 1), 'V', const Color(0xFF60A5FA)),
      ('Average power factor', _fixed(d.value('Avg_PF'), 3), '', AppTheme.success),
      ('Frequency', _fixed(d.value('HZ'), 2), 'Hz', _average),
    ];
    final counters = d.values['Total_Kwh_Imp']?.t;

    return [
      GridView.count(
        crossAxisCount: 4, // one row on the Radxa's wide screen
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.6,
        children: [
          for (final k in kpis)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.dividerColor.withOpacity(0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border(left: BorderSide(color: k.$4, width: 3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(text: k.$2, children: [
                        if (k.$3.isNotEmpty) TextSpan(text: ' ${k.$3}', style: TextStyle(fontSize: 12, color: muted)),
                      ]),
                      style: figures.copyWith(fontSize: 21, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(k.$1.toUpperCase(),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, letterSpacing: 0.5, color: muted)),
                ],
              ),
            ),
        ],
      ),
      heading('Each phase'),
      framed(_FullWidth(
        child: DataTable(
          headingRowHeight: 38,
          dataRowMinHeight: 38,
          dataRowMaxHeight: 38,
          columnSpacing: 22,
          headingTextStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
          dataTextStyle: figures.copyWith(fontSize: 13, color: theme.textTheme.bodyMedium?.color),
          columns: const [
            DataColumn(label: Text('Phase')),
            DataColumn(label: Text('V'), numeric: true),
            DataColumn(label: Text('A'), numeric: true),
            DataColumn(label: Text('kW'), numeric: true),
            DataColumn(label: Text('kVAr'), numeric: true),
            DataColumn(label: Text('kVA'), numeric: true),
            DataColumn(label: Text('PF'), numeric: true),
          ],
          rows: [
            for (var i = 0; i < 3; i++)
              DataRow(cells: [
                DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: _phaseColors[i], shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text(const ['R', 'Y', 'B'][i], style: const TextStyle(fontWeight: FontWeight.w600)),
                ])),
                DataCell(Text(_fixed(d.value('VLN${i + 1}'), 1))),
                DataCell(Text(_fixed(d.value('I${i + 1}'), 3))),
                DataCell(Text(_fixed(d.value('KW${i + 1}'), 3))),
                DataCell(Text(_fixed(d.value('KVAr${i + 1}'), 3))),
                DataCell(Text(_fixed(d.value('KVA${i + 1}'), 3))),
                DataCell(Text(_fixed(d.value('PF${i + 1}'), 3))),
              ]),
            DataRow(cells: [
              const DataCell(Text('Total', style: TextStyle(fontWeight: FontWeight.w600))),
              const DataCell(Text('')),
              const DataCell(Text('')),
              DataCell(Text(_fixed(d.value('Total_Kw'), 3))),
              DataCell(Text(_fixed(d.value('Total_KVAr'), 3))),
              DataCell(Text(_fixed(d.value('Total_kVA'), 3))),
              DataCell(Text(_fixed(d.value('Avg_PF'), 3))),
            ]),
          ],
        ),
      )),
      _LoadChart(data: d, muted: muted, heading: heading),
      heading('Energy and demand',
          counters == null ? 'counters not received yet' : 'counters read ${d.age(counters)}'),
      framed(Column(
        children: [
          for (final r in const [
            ('Total_Kwh_Imp', 'Active energy imported', 'kWh'),
            ('Net_Kwh(MAINS)', 'Net active energy, mains', 'kWh'),
            ('Net_Kwh(DG)', 'Net active energy, generator', 'kWh'),
            ('Max_DMD_KW', 'Maximum demand', 'kW'),
            ('Total_KVArh_Imp', 'Reactive energy imported', 'kVArh'),
          ])
            _ValueRow(
              label: r.$2,
              value: d.value(r.$1) == null ? '-' : '${_fixed(d.value(r.$1), 2)} ${r.$3}',
              when: d.values[r.$1] == null ? 'not received yet' : d.age(d.values[r.$1]!.t),
              muted: muted,
            ),
        ],
      )),
      heading('Estimated saving against a ducted system*'),
      framed(Column(
        children: [
          for (final r in <(String, double?, String Function(double?), bool)>[
            ('Right now (power)', d.value('Total_Kw'), _powerText, true),
            ('Last hour', d.lastHour?.kwh, _energyText, false),
            ('Since the meter was installed', d.totalKwh, _energyText, false),
            ('A year at the last hour\u2019s average', d.lastHour == null ? null : d.lastHour!.avgKw * 8760, _energyText, false),
          ])
            _ValueRow(
              label: r.$1,
              when: r.$2 == null
                  ? 'not enough readings yet'
                  : 'this AHU ${r.$3(r.$2)} · ducted, estimated* ${r.$3(r.$2! * d.ductedFactor)}',
              value: r.$2 == null
                  ? '-'
                  : '${submeterRupees(r.$2! * (d.ductedFactor - 1) * d.tariffRs)}${r.$4 ? ' / h' : ''}',
              muted: muted,
              valueColor: AppTheme.success,
            ),
        ],
      )),
      const SizedBox(height: 8),
      Text('* ${d.savingsNote}', style: TextStyle(fontSize: 11, height: 1.4, color: muted)),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: () => setState(() => _showAll = !_showAll),
        child: Text(_showAll ? 'Hide all parameters' : 'All parameters (${d.catalogue.isEmpty ? d.expected : d.catalogue.length})'),
      ),
      if (_showAll) ...[
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded),
            hintText: 'Filter, for example kWh',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
        ),
        ..._allParameters(d, muted, heading, framed),
      ],
    ];
  }

  List<Widget> _allParameters(SubmeterData d, Color muted, Widget Function(String, [String]) heading,
      Widget Function(Widget) framed) {
    final out = <Widget>[];
    String? group;
    var rows = <Widget>[];
    void flush() {
      if (group != null && rows.isNotEmpty) {
        out.add(heading(group));
        out.add(framed(Column(children: rows)));
      }
      rows = <Widget>[];
    }

    for (final p in d.catalogue) {
      if (p.group != group) {
        flush();
        group = p.group;
      }
      final search = '${p.label} ${p.name} ${p.register} ${p.unit} ${p.group}'.toLowerCase();
      if (_filter.isNotEmpty && !search.contains(_filter)) continue;
      final v = d.values[p.name];
      rows.add(_ValueRow(
        label: p.label,
        value: v == null ? '-' : '${_fixed(v.v, _decimals[p.unit] ?? 3)}${p.unit.isEmpty ? '' : ' ${p.unit}'}',
        when: v == null ? 'not received yet' : d.age(v.t),
        muted: muted,
      ));
    }
    flush();
    if (out.isEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.all(16),
        child: Text('No parameter matches the filter.', style: TextStyle(color: muted)),
      ));
    }
    return out;
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.data, required this.muted});
  final SubmeterData data;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final live = data.live;
    final color = live ? AppTheme.success : muted;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: color.withOpacity(0.16), borderRadius: BorderRadius.circular(999)),
          child: Text(live ? 'LIVE' : 'NOT REPORTING',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: color)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${live ? 'Updated' : 'Last reading'} ${data.age(data.lastReading)} · ${data.filled} of ${data.expected} values · ${data.sourceLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ),
      ],
    );
  }
}

class _Basic extends StatelessWidget {
  const _Basic({required this.data, required this.muted});
  final SubmeterData data;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final volts = data.highest(const ['VLN1', 'VLN2', 'VLN3']);
    final pf = data.value('Avg_PF');
    final hz = data.value('HZ');
    final energy = data.value('Total_Kwh_Imp') ?? data.value('Net_Kwh(MAINS)');
    final tiles = <(IconData, String, ({String value, String unit}))>[
      (Icons.power_settings_new_rounded, 'Load', submeterWhole(data.value('Total_Kw'), 'kW', 'W')),
      (Icons.bolt_rounded, 'Voltage', (value: volts == null ? '-' : volts.round().toString(), unit: volts == null ? '' : 'V')),
      (Icons.show_chart_rounded, 'Current', submeterWhole(data.highest(const ['I1', 'I2', 'I3']), 'A', 'mA')),
      (Icons.speed_rounded, 'Power factor', (value: pf == null ? '-' : (pf.abs() * 100).round().toString(), unit: pf == null ? '' : '%')),
      (Icons.waves_rounded, 'Frequency', (value: hz == null ? '-' : hz.round().toString(), unit: hz == null ? '' : 'Hz')),
      (Icons.insights_rounded, 'Energy used', submeterWhole(energy, 'kWh', 'Wh')),
    ];
    return Column(
      children: [
        GridView.count(
          crossAxisCount: 3, // six tiles in two rows on the Radxa's wide screen
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 2.1,
          children: [
            for (final t in tiles)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.dividerColor.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.dividerColor.withOpacity(0.18)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(radius: 18, backgroundColor: primary.withOpacity(0.14), child: Icon(t.$1, color: primary, size: 20)),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(text: t.$3.value, children: [
                          if (t.$3.unit.isNotEmpty)
                            TextSpan(text: ' ${t.$3.unit}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: muted)),
                        ]),
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(t.$2.toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: 0.6, color: muted)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.success.withOpacity(0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.success.withOpacity(0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data.totalKwh == null
                    ? '-'
                    : '₹ ${_grouped(data.totalKwh! * (data.ductedFactor - 1) * data.tariffRs)}*',
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppTheme.success),
              ),
              Text('Estimated saving against a conventional ducted system since this meter was installed.',
                  style: TextStyle(fontSize: 12, color: muted)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text('* ${data.savingsNote}', style: TextStyle(fontSize: 11, height: 1.4, color: muted)),
        const SizedBox(height: 12),
        Text('Advanced shows every figure.', style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value, required this.when, required this.muted, this.valueColor});
  final Color? valueColor;
  final String label;
  final String value;
  final String when;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.1)))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13)),
                Text(when, style: TextStyle(fontSize: 11, color: muted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(value,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: valueColor, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// Total load over the last hour: zero-based scale, clock times, average line,
/// peak marker, breaks where readings stopped, and a touch read-out.
class _LoadChart extends StatelessWidget {
  const _LoadChart({required this.data, required this.muted, required this.heading});
  final SubmeterData data;
  final Color muted;
  final Widget Function(String, [String]) heading;

  static const double _gap = 45;
  static const double _span = 3600;

  static double _niceStep(double range, int count) {
    final raw = range / count;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final n = raw / mag;
    return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 2.5 ? 2.5 : n <= 5 ? 5 : 10) * mag;
  }

  String _clock(double serverSeconds, {bool seconds = false}) {
    final skew = data.serverNow - data.fetchedAt.millisecondsSinceEpoch / 1000;
    final d = DateTime.fromMillisecondsSinceEpoch(((serverSeconds - skew) * 1000).round());
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.hour)}:${p(d.minute)}${seconds ? ':${p(d.second)}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final end = data.now, start = end - _span;
    final pts = data.history.where((p) => p.t >= start && p.kw.isFinite).toList();
    if (pts.length < 2) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading('Total load, last hour'),
        Container(
          height: 120,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor.withOpacity(0.18)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text('Not enough readings yet. The chart fills as the meter reports.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: muted)),
        ),
      ]);
    }

    var peak = pts.first, low = pts.first;
    double area = 0, covered = 0;
    var gaps = 0;
    final runs = <List<({double t, double kw})>>[
      [pts.first]
    ];
    for (var i = 1; i < pts.length; i++) {
      if (pts[i].kw > peak.kw) peak = pts[i];
      if (pts[i].kw < low.kw) low = pts[i];
      final dt = pts[i].t - pts[i - 1].t;
      if (dt > _gap) {
        gaps++;
        runs.add([]);
      } else {
        area += (pts[i].kw + pts[i - 1].kw) / 2 * dt;
        covered += dt;
      }
      runs.last.add(pts[i]);
    }
    final avg = covered > 0 ? area / covered : pts.last.kw;
    final small = peak.kw < 1;
    final k = small ? 1000.0 : 1.0;
    final unit = small ? 'W' : 'kW';
    final dec = small ? (peak.kw * 1000 < 10 ? 2 : 1) : 3;
    String show(double kw) => '${(kw * k).toStringAsFixed(dec)} $unit';
    final wh = area / 3600 * 1000;
    final energy = wh < 1000 ? '${wh.toStringAsFixed(wh < 10 ? 2 : 1)} Wh' : '${(wh / 1000).toStringAsFixed(3)} kWh';

    var top = math.max(peak.kw * k * 1.15, 1e-6);
    final step = _niceStep(top, 4);
    top = (top / step).ceil() * step;
    final tickDecimals = step >= 1 ? 0 : math.min(4, (-(math.log(step) / math.ln10)).ceil() + 1);
    final axisStyle = TextStyle(fontSize: 10, color: muted);

    final stats = [('Now', show(pts.last.kw)), ('Average', show(avg)), ('Peak ${_clock(peak.t)}', show(peak.kw)), ('Lowest', show(low.kw)), ('Energy used', energy)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Total load, last hour', '${pts.length} readings, ${(covered / 60).round()} of 60 min'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in stats)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: theme.dividerColor.withOpacity(0.06), borderRadius: BorderRadius.circular(10)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.$2, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                  Text(s.$1.toUpperCase(), style: TextStyle(fontSize: 9.5, letterSpacing: 0.5, color: muted)),
                ]),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 220,
          child: LineChart(
            duration: Duration.zero,
            LineChartData(
              minX: start,
              maxX: end,
              minY: 0,
              maxY: top,
              clipData: const FlClipData.all(),
              borderData: FlBorderData(
                show: true,
                border: Border(bottom: BorderSide(color: muted.withOpacity(0.5)), left: BorderSide(color: muted.withOpacity(0.2))),
              ),
              gridData: FlGridData(
                horizontalInterval: step,
                verticalInterval: 600,
                getDrawingHorizontalLine: (_) => FlLine(color: muted.withOpacity(0.16), strokeWidth: 1),
                getDrawingVerticalLine: (_) => FlLine(color: muted.withOpacity(0.09), strokeWidth: 1),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  axisNameWidget: Text(unit, style: axisStyle.copyWith(fontWeight: FontWeight.w700)),
                  axisNameSize: 14,
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    interval: step,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(value.toStringAsFixed(tickDecimals), style: axisStyle),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    interval: 900,
                    getTitlesWidget: (value, meta) {
                      // fl_chart also labels both ends; keep only the round clock marks in between
                      if (value <= meta.min + 120 || value >= meta.max - 120) return const SizedBox.shrink();
                      return SideTitleWidget(meta: meta, child: Text(_clock(value), style: axisStyle));
                    },
                  ),
                ),
              ),
              extraLinesData: ExtraLinesData(horizontalLines: [
                HorizontalLine(y: avg * k, color: _average, strokeWidth: 1.5, dashArray: const [6, 5]),
              ]),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => theme.scaffoldBackgroundColor,
                  tooltipBorder: BorderSide(color: primary.withOpacity(0.6)),
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        '${s.y.toStringAsFixed(dec)} $unit\n${_clock(s.x, seconds: true)}',
                        TextStyle(color: theme.textTheme.bodyMedium?.color, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                for (final run in runs)
                  LineChartBarData(
                    spots: [for (final p in run) FlSpot(p.t, p.kw * k)],
                    color: primary,
                    barWidth: 1.8,
                    isCurved: false,
                    dotData: FlDotData(show: run.length == 1),
                    belowBarData: BarAreaData(show: true, color: primary.withOpacity(0.16)),
                  ),
                LineChartBarData(
                  spots: [FlSpot(peak.t, peak.kw * k)],
                  color: AppTheme.error,
                  barWidth: 0,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (_, __, ___, ____) =>
                        FlDotCirclePainter(radius: 4.5, color: AppTheme.error, strokeWidth: 2, strokeColor: theme.cardColor),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            _legend(primary, 'Total load', muted),
            _legend(_average, 'Average', muted),
            _legend(AppTheme.error, 'Peak', muted, dot: true),
            if (gaps > 0)
              Text('$gaps ${gaps == 1 ? 'break' : 'breaks'}: no readings for over ${_gap.round()} s',
                  style: TextStyle(fontSize: 11, color: muted)),
          ],
        ),
      ],
    );
  }

  Widget _legend(Color color, String text, Color muted, {bool dot = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: dot ? 8 : 16,
            height: dot ? 8 : 2,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(dot ? 4 : 1)),
          ),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 11, color: muted)),
        ],
      );
}

/// Lets a table fill the popup's width, and scroll sideways if it is wider.
class _FullWidth extends StatelessWidget {
  const _FullWidth({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(constraints: BoxConstraints(minWidth: box.maxWidth), child: child),
      ),
    );
  }
}
