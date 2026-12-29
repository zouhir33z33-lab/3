import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/test_constants.dart';
import '../models/models.dart';
import '../providers/core_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/students_provider.dart';
import '../services/brightness_service.dart';
import '../services/test_repository.dart';
import '../themes/app_colors.dart';

/// Saisie des résultats d'un sport : liste de la classe avec deux essais par élève.
///  • course de vitesse : un chronomètre par élève ; le temps arrêté s'inscrit automatiquement
///    dans l'essai 1, puis dans l'essai 2 (seulement quand TOUS les élèves ont fini l'essai 1).
///    L'icône « soleil » ouvre le mode terrain plein écran (chronomètre + statuts) ;
///  • saut en longueur / lancer du poids : saisie manuelle des deux essais.
/// Les élèves dispensés sont enregistrés automatiquement « معفى ».
class TestEntryScreen extends ConsumerStatefulWidget {
  final SchoolClass schoolClass;
  final Term term;
  final String kind;
  final TestSport sport;
  const TestEntryScreen({
    super.key,
    required this.schoolClass,
    required this.term,
    required this.kind,
    required this.sport,
  });

  @override
  ConsumerState<TestEntryScreen> createState() => _TestEntryScreenState();
}

class _TestEntryScreenState extends ConsumerState<TestEntryScreen> {
  bool _loading = true;
  List<Student> _students = [];
  final Map<int, TestResult> _res = {};
  final Map<int, Stopwatch> _running = {};
  final Map<int, int> _target = {}; // essai visé par le chronomètre en cours
  final Map<String, TextEditingController> _ctrl = {};
  final ValueNotifier<int> _rev = ValueNotifier(0); // notifie le mode terrain
  Timer? _ticker;

  bool get _locked => widget.term.isLocked;
  bool get _chrono => widget.sport.chrono;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _rev.dispose();
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _bump() => _rev.value++;

  Future<void> _load() async {
    final repo = ref.read(testRepositoryProvider);
    final students = await ref.read(studentsProvider(widget.schoolClass.id!).future);
    final res = await repo.results(widget.schoolClass.id!, widget.term.id!, widget.kind, widget.sport.code);
    _students = students;
    _res
      ..clear()
      ..addAll(res);
    // les élèves dispensés sont enregistrés automatiquement « معفى »
    if (!_locked) {
      for (final s in students) {
        if (s.isExempt && _res[s.id!]?.a1 == null) {
          _res[s.id!] = TestResult(s.id!, kExemptValue, kExemptValue);
          await _persist(s.id!, 1, kExemptValue);
          await _persist(s.id!, 2, kExemptValue);
        }
      }
    }
    for (final s in students) {
      final r = _res[s.id!];
      _ctrl['${s.id}_1'] = TextEditingController(text: _text(r?.a1));
      _ctrl['${s.id}_2'] = TextEditingController(text: _text(r?.a2));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _persist(int studentId, int attempt, double? value) =>
      ref.read(testRepositoryProvider).saveAttempt(
            classId: widget.schoolClass.id!,
            termId: widget.term.id!,
            kind: widget.kind,
            sport: widget.sport.code,
            studentId: studentId,
            attempt: attempt,
            value: value,
          );

  // ───────────── utilitaires ─────────────

  static String _num(double v) {
    final t = v.toStringAsFixed(2);
    return t.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  String _text(double? v) => v == null ? '' : (v < 0 ? statusShort(v) : _num(v));

  double? _parse(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final st = statusFromShort(t);
    if (st != null) return st;
    final v = double.tryParse(t.replaceAll(',', '.'));
    if (v == null || v < 0) return null;
    return v;
  }

  String _show(double? v) {
    if (v == null) return '—';
    if (v < 0) return ref.read(trProvider)(statusKey(v));
    return _chrono ? fmtSeconds(v) : _num(v);
  }

  Future<void> _save(int studentId, int attempt, double? value) async {
    final cur = _res[studentId] ?? TestResult(studentId, null, null);
    setState(() => _res[studentId] = cur.withAttempt(attempt, value));
    _bump();
    await _persist(studentId, attempt, value);
  }

  // ───────────── règles du chronomètre ─────────────

  List<Student> get _required => _students.where((s) => !s.isExempt).toList();

  bool get _allDoneA1 => _required.every((s) => _res[s.id!]?.a1 != null);

  int get _doneA1 => _required.where((s) => _res[s.id!]?.a1 != null).length;

  /// Essai dans lequel le prochain temps sera inscrit (null = aucun possible pour l'instant).
  int? _nextTarget(int id) {
    final r = _res[id];
    if (isStatusValue(r?.a1)) return null; // élève absent / malade / dispensé…
    if (r?.a1 == null) return 1;
    if (r?.a2 == null && _allDoneA1) return 2;
    return null;
  }

  void _syncTicker() {
    if (_running.isNotEmpty && _ticker == null) {
      _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!mounted) return;
        setState(() {});
        _bump();
      });
    } else if (_running.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Démarre le chronomètre d'un élève. Retourne false si impossible (message affiché).
  bool _startWatch(Student s) {
    final tr = ref.read(trProvider);
    final id = s.id!;
    if (_locked || s.isExempt || _running.containsKey(id)) return false;
    final target = _nextTarget(id);
    if (target == null) {
      final r = _res[id];
      if (isStatusValue(r?.a1)) {
        _snack(tr('ts_st_excluded'));
      } else if (r?.a1 != null && r?.a2 == null && !_allDoneA1) {
        _snack(tr('ts_wait_all'));
      } else {
        _snack(tr('ts_both_done'));
      }
      return false;
    }
    setState(() {
      _running[id] = Stopwatch()..start();
      _target[id] = target;
    });
    _syncTicker();
    _bump();
    return true;
  }

  /// Arrête le chronomètre et inscrit automatiquement le temps dans l'essai visé.
  Future<bool> _stopWatch(Student s) async {
    final id = s.id!;
    final sw = _running[id];
    if (sw == null) return false;
    sw.stop();
    final secs = (sw.elapsedMilliseconds / 10).round() / 100.0;
    final attempt = _target[id] ?? 1;
    _running.remove(id);
    _target.remove(id);
    _syncTicker();
    await _save(id, attempt, secs);
    return true;
  }

  /// Remet le chronomètre à zéro sans rien enregistrer.
  void _resetWatch(Student s) {
    final id = s.id!;
    if (_running.remove(id) != null) {
      _target.remove(id);
      _syncTicker();
      setState(() {});
      _bump();
    }
  }

  void _onChrono(Student s) {
    if (_running.containsKey(s.id!)) {
      _stopWatch(s);
    } else {
      _startWatch(s);
    }
  }

  /// Statut (مريض / غائب / بدون لباس / معفى) à la place d'un temps : un élève écarté à l'essai 1
  /// l'est aussi pour l'essai 2.
  Future<void> _setStatus(Student s, double code) async {
    final id = s.id!;
    if (_locked) return;
    if (_running.remove(id) != null) {
      _target.remove(id);
      _syncTicker();
    }
    final r = _res[id];
    final firstAttempt = r?.a1 == null || isStatusValue(r?.a1);
    if (firstAttempt) await _save(id, 1, code); // écarté dès l'essai 1 : aussi pour l'essai 2
    await _save(id, 2, code);
  }

  // ───────────── édition manuelle (chronométrage) ─────────────

  Future<void> _edit(Student s, int attempt) async {
    final tr = ref.read(trProvider);
    final id = s.id!;
    if (_locked || s.isExempt || _running.containsKey(id)) return;
    final r = _res[id];
    final cur = attempt == 1 ? r?.a1 : r?.a2;
    final ctrl = TextEditingController(text: (cur == null || cur < 0) ? '' : _num(cur));
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${s.fullName} • ${tr('ts_attempt$attempt')}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: tr('ts_enter_value'),
            suffixText: tr(widget.sport.unitKey),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: Text(tr('delete'), style: const TextStyle(color: AppColors.absent))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'abs'), child: Text(tr('ts_st_absent'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(tr('save'))),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    switch (choice) {
      case 'del':
        await _save(id, attempt, null);
      case 'abs':
        await _save(id, attempt, kAbsentValue);
      case 'save':
        final v = _parse(text);
        if (v != null) await _save(id, attempt, v);
    }
  }

  // ───────────── meilleur résultat ─────────────

  double? _best(TestResult? r) {
    final vals = [r?.a1, r?.a2].whereType<double>().where((v) => v > 0).toList();
    if (vals.isEmpty) return null;
    vals.sort();
    return widget.sport.lowerIsBetter ? vals.first : vals.last;
  }

  // ───────────── mode terrain ─────────────

  void _openField() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _SprintField(host: this)));
  }

  // ───────────── interface (liste) ─────────────

  Widget _chronoCell(Student s, int attempt) {
    final tr = ref.read(trProvider);
    final id = s.id!;
    final r = _res[id];
    final v = attempt == 1 ? r?.a1 : r?.a2;
    final sw = _running[id];
    final live = sw != null && _target[id] == attempt;
    final text = live ? fmtSeconds(sw!.elapsedMilliseconds / 1000) : _show(v);
    return InkWell(
      onTap: () => _edit(s, attempt),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: live ? const Color(0xFFFFF3E0) : const Color(0xFFF4F7FB),
          border: Border.all(color: live ? AppColors.orange : const Color(0xFFD6DEE9)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(children: [
          Text(tr('ts_attempt$attempt'), style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: live ? AppColors.orange : (v != null && v < 0 ? AppColors.absent : AppColors.primary),
                )),
          ),
        ]),
      ),
    );
  }

  Widget _chronoButton(Student s) {
    final id = s.id!;
    final running = _running.containsKey(id);
    final disabled = _locked || s.isExempt;
    final color = running ? AppColors.absent : AppColors.present;
    return SizedBox(
      width: 52,
      height: 52,
      child: FilledButton(
        onPressed: disabled ? null : () => _onChrono(s),
        style: FilledButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: color,
          disabledBackgroundColor: Colors.grey.shade300,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Icon(running ? Icons.stop : Icons.play_arrow, size: 30, color: Colors.white),
      ),
    );
  }

  Widget _manualField(Student s, int attempt) {
    final tr = ref.read(trProvider);
    final id = s.id!;
    final c = _ctrl['${id}_$attempt']!;
    final isStatus = statusFromShort(c.text) != null;
    return TextField(
      controller: c,
      enabled: !_locked && !s.isExempt,
      textAlign: TextAlign.center,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primary),
      decoration: InputDecoration(
        labelText: tr('ts_attempt$attempt'),
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF4F7FB),
        suffixText: isStatus ? null : tr(widget.sport.unitKey),
        suffixIcon: IconButton(
          tooltip: tr('ts_st_absent'),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          icon: Text('غ',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: c.text == 'غ' ? AppColors.absent : Colors.grey.shade500)),
          onPressed: (_locked || s.isExempt)
              ? null
              : () {
                  final absent = c.text == 'غ';
                  c.text = absent ? '' : 'غ';
                  _save(id, attempt, absent ? null : kAbsentValue);
                },
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onChanged: (t) {
        final v = _parse(t);
        // une saisie incomplète (« 4. ») n'efface pas la valeur déjà enregistrée
        if (t.trim().isEmpty || v != null) _save(id, attempt, v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = ref.watch(trProvider);
    final sport = widget.sport;
    final phase = _allDoneA1 ? 2 : 1;
    return Scaffold(
      appBar: AppBar(
        title: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr(sport.trKey), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Text('${widget.schoolClass.name} • ${tr(kindKey(widget.kind))} • ${tr('ts_term_${widget.term.termNumber}')}',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ]),
        actions: [
          if (_chrono)
            IconButton(
              tooltip: tr('ts_f_sun'),
              icon: const Icon(Icons.wb_sunny_outlined),
              onPressed: _loading ? null : _openField,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_locked)
                  Container(
                    width: double.infinity,
                    color: const Color(0xFFFFEBEE),
                    padding: const EdgeInsets.all(8),
                    child: Text(tr('ts_locked'), textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.absent, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                if (_chrono)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F2FD),
                      border: Border.all(color: const Color(0xFF90CAF9)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(children: [
                      const Icon(Icons.timer, color: AppColors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('ts_phase_$phase'), style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text(
                            phase == 1
                                ? '$_doneA1 / ${_required.length} ${tr('ts_done_count')}'
                                : tr('ts_phase2_hint'),
                            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                Expanded(
                  child: _students.isEmpty
                      ? Center(child: Text(tr('no_students')))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                          itemCount: _students.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final s = _students[i];
                            final best = _best(_res[s.id!]);
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 6, offset: const Offset(0, 2))],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(children: [
                                    CircleAvatar(
                                      radius: 15,
                                      backgroundColor: AppColors.present.withOpacity(0.15),
                                      child: Text('${i + 1}',
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.present)),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(s.fullName,
                                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                    ),
                                    if (s.isExempt)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                            color: const Color(0xFFE1F5FE), borderRadius: BorderRadius.circular(8)),
                                        child: Text(tr('ts_st_exempt'),
                                            style: const TextStyle(fontSize: 11, color: Color(0xFF0277BD), fontWeight: FontWeight.bold)),
                                      )
                                    else if (best != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                            color: AppColors.present.withOpacity(0.10), borderRadius: BorderRadius.circular(8)),
                                        child: Text(
                                          '${tr('ts_best')} : ${_chrono ? fmtSeconds(best) : _num(best)} ${tr(sport.unitKey)}',
                                          style: const TextStyle(fontSize: 11, color: AppColors.present, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                  ]),
                                  const SizedBox(height: 10),
                                  if (_chrono)
                                    Row(children: [
                                      Expanded(child: _chronoCell(s, 1)),
                                      const SizedBox(width: 8),
                                      Expanded(child: _chronoCell(s, 2)),
                                      const SizedBox(width: 10),
                                      _chronoButton(s),
                                    ])
                                  else
                                    Row(children: [
                                      Expanded(child: _manualField(s, 1)),
                                      const SizedBox(width: 10),
                                      Expanded(child: _manualField(s, 2)),
                                    ]),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

// ═══════════════════════ Mode terrain du chronométrage ═══════════════════════

/// Écran plein écran sombre (comme le mode terrain de l'appel) pour la course de vitesse :
/// chronomètre (démarrer / arrêter / remise à zéro) à la place du bouton « حاضر » et statuts
/// (مريض، غائب، بدون لباس رياضي، معفى) à la place du bouton « غائب ».
class _SprintField extends StatefulWidget {
  final _TestEntryScreenState host;
  const _SprintField({required this.host});

  @override
  State<_SprintField> createState() => _SprintFieldState();
}

class _SprintFieldState extends State<_SprintField> {
  int _index = 0;
  bool _cardMode = true;
  bool _sun = false;

  _TestEntryScreenState get h => widget.host;
  String t(String key) => h.ref.read(trProvider)(key);

  Color get _bg => _sun ? const Color(0xFFF4F6F8) : const Color(0xFF0B1220);
  Color get _panel => _sun ? Colors.white : const Color(0xFF111A2C);
  Color get _fg => _sun ? Colors.black87 : Colors.white;

  @override
  void dispose() {
    BrightnessService.reset();
    super.dispose();
  }

  // ───────────── helpers de données ─────────────

  List<Student> get _students => h._students;

  int get _phase => h._allDoneA1 ? 2 : 1;

  int get _phaseDone => _students.where((s) {
        final r = h._res[s.id!];
        return (_phase == 1 ? r?.a1 : r?.a2) != null;
      }).length;

  void _goNext() {
    if (_index < _students.length - 1) {
      setState(() => _index++);
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _stop(Student s) async {
    if (await h._stopWatch(s)) _goNext();
  }

  Future<void> _status(Student s, double code) async {
    await h._setStatus(s, code);
    if (mounted) _goNext();
  }

  // ───────────── éléments d'interface ─────────────

  Widget _bigButton(String label, IconData icon, Color color, VoidCallback? onTap, {double h = 60, double fs = 18}) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: h,
        decoration: BoxDecoration(color: enabled ? color : color.withOpacity(0.25), borderRadius: BorderRadius.circular(16)),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(label, style: TextStyle(color: Colors.white.withOpacity(enabled ? 1 : 0.5), fontSize: fs, fontWeight: FontWeight.bold)),
            const SizedBox(width: 6),
            Icon(icon, color: Colors.white.withOpacity(enabled ? 1 : 0.5), size: fs + 2),
          ]),
        ),
      ),
    );
  }

  Widget _tab(String label, IconData icon, bool sel, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 38,
          decoration: BoxDecoration(color: sel ? const Color(0xFF2563EB) : Colors.transparent, borderRadius: BorderRadius.circular(11)),
          alignment: Alignment.center,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(label, style: TextStyle(color: sel ? Colors.white : _fg.withOpacity(0.7), fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(width: 5),
            Icon(icon, size: 14, color: sel ? Colors.white : _fg.withOpacity(0.7)),
          ]),
        ),
      );

  Color _statusColor(double v) => switch (v.round()) {
        -1 => const Color(0xFFDC2626),
        -2 => const Color(0xFF8D6E63),
        -3 => const Color(0xFF7C3AED),
        _ => const Color(0xFF0288D1),
      };

  /// Pastille d'état de l'élève : résultat enregistré, statut ou « pas encore ».
  Widget _statePill(Student s) {
    final r = h._res[s.id!];
    final ph = _phase;
    final v = ph == 1 ? r?.a1 : r?.a2;
    final waiting = r?.a1 != null && r?.a2 == null && !isStatusValue(r?.a1);
    String text;
    Color color;
    if (isStatusValue(r?.a1) || isStatusValue(v)) {
      final st = isStatusValue(r?.a1) ? r!.a1! : v!;
      text = t(statusKey(st));
      color = _statusColor(st);
    } else if (v != null) {
      text = '✓ ${t('ts_f_recorded')} : ${fmtSeconds(v)} ${t('ts_unit_s')}';
      color = const Color(0xFF16A34A);
    } else if (waiting && !h._allDoneA1) {
      text = '${t('ts_attempt1')} : ${fmtSeconds(r!.a1!)} • ${t('ts_wait_all')}';
      color = const Color(0xFF475569);
    } else {
      text = t('ts_f_not_recorded');
      color = const Color(0xFF475569);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: h._rev,
      builder: (context, _, __) {
        final n = _students.length;
        final done = _phaseDone;
        final pct = n == 0 ? 0 : (done * 100 ~/ n);
        return Scaffold(
          backgroundColor: _bg,
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(children: [
                    InkWell(
                      onTap: () {
                        setState(() => _sun = !_sun);
                        _sun ? BrightnessService.max() : BrightnessService.reset();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(border: Border.all(color: const Color(0xFFFFA000)), borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          Text(t('ts_f_sun'), style: const TextStyle(color: Color(0xFFFFA000), fontSize: 11, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 4),
                          const Icon(Icons.wb_sunny, size: 14, color: Color(0xFFFFA000)),
                        ]),
                      ),
                    ),
                    const Spacer(),
                    Column(children: [
                      Text(h.widget.schoolClass.name, style: TextStyle(color: _fg, fontSize: 17, fontWeight: FontWeight.bold)),
                      Text('${t(h.widget.sport.trKey)} • ${t(kindKey(h.widget.kind))}',
                          style: TextStyle(color: _fg.withOpacity(0.6), fontSize: 10.5)),
                    ]),
                    const Spacer(),
                    InkWell(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: _panel, border: Border.all(color: Colors.white24), borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          Text(t('ts_f_exit'), style: TextStyle(color: _fg, fontWeight: FontWeight.bold, fontSize: 12)),
                          const SizedBox(width: 4),
                          Icon(Icons.close, size: 14, color: _fg),
                        ]),
                      ),
                    ),
                  ]),
                ),
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: _panel, border: Border.all(color: Colors.white12), borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    Expanded(child: _tab(t('ts_f_card'), Icons.style, _cardMode, () => setState(() => _cardMode = true))),
                    Expanded(child: _tab(t('ts_f_list'), Icons.list, !_cardMode, () => setState(() => _cardMode = false))),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(children: [
                    Text('$pct%', style: TextStyle(color: _fg.withOpacity(0.6), fontSize: 10)),
                    const Spacer(),
                    Text('${t('ts_attempt$_phase')} : $done / $n',
                        style: const TextStyle(color: Color(0xFFFFC107), fontSize: 12, fontWeight: FontWeight.bold)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: n == 0 ? 0 : done / n, minHeight: 4, backgroundColor: Colors.white12, color: const Color(0xFF16A34A)),
                  ),
                ),
                Expanded(child: n == 0 ? const SizedBox() : (_cardMode ? _card() : _list())),
              ],
            ),
          ),
        );
      },
    );
  }

  // ───────────── mode « بطاقة 1 بـ 1 » ─────────────

  Widget _card() {
    final s = _students[_index];
    final id = s.id!;
    final girl = s.gender == 'F';
    final sw = h._running[id];
    final running = sw != null;
    final elapsed = running ? sw.elapsedMilliseconds / 1000 : 0.0;
    final blocked = h._locked || s.isExempt;
    final canStart = !blocked && !running;
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v > 200 && _index > 0) setState(() => _index--);
        if (v < -200 && _index < _students.length - 1) setState(() => _index++);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Column(
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(color: _panel, border: Border.all(color: Colors.white12), borderRadius: BorderRadius.circular(24)),
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (s.tag.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                        decoration: BoxDecoration(
                            color: const Color(0x222563EB), border: Border.all(color: const Color(0xFF3B82F6)), borderRadius: BorderRadius.circular(12)),
                        child: Text('${s.tag} #', style: const TextStyle(color: Color(0xFF60A5FA), fontSize: 17, fontWeight: FontWeight.bold)),
                      ),
                    const SizedBox(height: 6),
                    Text('${h.widget.schoolClass.name} • ${girl ? 'FILLE' : 'GARÇON'}',
                        style: TextStyle(color: _fg.withOpacity(0.5), fontSize: 11)),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: FittedBox(
                        child: Text(s.lastName, style: TextStyle(color: _fg, fontSize: 32, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: FittedBox(
                        child: Text(s.firstName, style: const TextStyle(color: Color(0xFFFFC107), fontSize: 34, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // chronomètre
                    Text(
                      fmtSeconds(elapsed),
                      style: TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.bold,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: running ? const Color(0xFFFFA000) : _fg.withOpacity(0.85),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _statePill(s),
                  ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // chronomètre : démarrer / arrêter / remise à zéro (à la place du bouton « حاضر »)
            Row(children: [
              Expanded(child: _bigButton(t('ts_f_start'), Icons.play_arrow, const Color(0xFF16A34A), canStart ? () => h._startWatch(s) : null, fs: 17)),
              const SizedBox(width: 8),
              Expanded(child: _bigButton(t('ts_f_stop'), Icons.stop, const Color(0xFFDC2626), running ? () => _stop(s) : null, fs: 17)),
              const SizedBox(width: 8),
              Expanded(child: _bigButton(t('ts_f_reset'), Icons.restart_alt, const Color(0xFFD97706), running ? () => h._resetWatch(s) : null, fs: 15)),
            ]),
            const SizedBox(height: 8),
            // statuts (à la place du bouton « غائب »)
            Row(children: [
              Expanded(child: _bigButton(t('ts_st_sick'), Icons.local_hospital, const Color(0xFF8D6E63), blocked ? null : () => _status(s, kSickValue), h: 50, fs: 15)),
              const SizedBox(width: 8),
              Expanded(child: _bigButton(t('ts_st_absent'), Icons.cancel, const Color(0xFFDC2626), blocked ? null : () => _status(s, kAbsentValue), h: 50, fs: 15)),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _bigButton(t('ts_st_nokit'), Icons.checkroom, const Color(0xFF7C3AED), blocked ? null : () => _status(s, kNoKitValue), h: 50, fs: 14)),
              const SizedBox(width: 8),
              Expanded(child: _bigButton(t('ts_st_exempt'), Icons.health_and_safety, const Color(0xFF0288D1), h._locked ? null : () => _status(s, kExemptValue), h: 50, fs: 15)),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                InkWell(
                  onTap: _goNext,
                  child: Text(_index < _students.length - 1 ? '← ${t('ts_f_next')}' : '← ${t('ts_f_finish')}',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                const Spacer(),
                Text(t('ts_f_swipe'), style: TextStyle(color: _fg.withOpacity(0.4), fontSize: 10)),
                const Spacer(),
                InkWell(
                  onTap: _index > 0 ? () => setState(() => _index--) : null,
                  child: Text('${t('ts_f_prev')} →', style: TextStyle(color: _fg.withOpacity(_index > 0 ? 0.7 : 0.25), fontSize: 12)),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────── mode « قائمة مكبرة » ─────────────

  Future<void> _pickStatus(Student s) async {
    final picked = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: _panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.fullName, textAlign: TextAlign.center, style: TextStyle(color: _fg, fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 10),
            for (final v in [kSickValue, kAbsentValue, kNoKitValue, kExemptValue])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () => Navigator.pop(ctx, v),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: _bg, border: Border.all(color: Colors.white12), borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Icon(Icons.circle, size: 14, color: _statusColor(v)),
                      const Spacer(),
                      Text(t(statusKey(v)), style: TextStyle(color: _fg, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
    if (picked != null) await h._setStatus(s, picked);
  }

  Widget _list() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      itemCount: _students.length,
      itemBuilder: (_, i) {
        final s = _students[i];
        final id = s.id!;
        final r = h._res[id];
        final sw = h._running[id];
        final running = sw != null;
        final blocked = h._locked || s.isExempt;
        String shown(double? v) => v == null ? '—' : (v < 0 ? t(statusKey(v)) : fmtSeconds(v));
        final live = running ? fmtSeconds(sw.elapsedMilliseconds / 1000) : null;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: _panel, border: Border.all(color: Colors.white12), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.fullName, overflow: TextOverflow.ellipsis, style: TextStyle(color: _fg, fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                  live != null
                      ? live
                      : '${t('ts_attempt1')} ${shown(r?.a1)}   •   ${t('ts_attempt2')} ${shown(r?.a2)}',
                  style: TextStyle(
                    color: running ? const Color(0xFFFFA000) : _fg.withOpacity(0.75),
                    fontSize: running ? 20 : 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ]),
            ),
            InkWell(
              onTap: blocked ? null : () => _pickStatus(s),
              child: Container(
                width: 44, height: 44,
                margin: const EdgeInsetsDirectional.only(start: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _bg, border: Border.all(color: Colors.white12), borderRadius: BorderRadius.circular(12)),
                child: Text('...', style: TextStyle(color: _fg.withOpacity(blocked ? 0.25 : 0.8), fontWeight: FontWeight.bold, fontSize: 18)),
              ),
            ),
            InkWell(
              onTap: blocked ? null : () => h._onChrono(s),
              child: Container(
                width: 52, height: 44,
                margin: const EdgeInsetsDirectional.only(start: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: blocked ? Colors.grey.shade700 : (running ? const Color(0xFFDC2626) : const Color(0xFF16A34A)),
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(running ? Icons.stop : Icons.play_arrow, color: Colors.white, size: 28),
              ),
            ),
          ]),
        );
      },
    );
  }
}
