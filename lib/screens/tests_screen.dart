import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/levels.dart';
import '../constants/test_constants.dart';
import '../models/models.dart';
import '../providers/academic_providers.dart';
import '../providers/classes_provider.dart';
import '../providers/core_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/students_provider.dart';
import '../themes/app_colors.dart';
import 'test_entry_screen.dart';

/// Onglet « الاختبارات » : trimestre → classe → type d'évaluation → sports par domaine.
class TestsScreen extends ConsumerWidget {
  const TestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = ref.watch(trProvider);
    final terms = ref.watch(termsProvider).valueOrNull ?? const <Term>[];
    return Scaffold(
      appBar: AppBar(title: Text(tr('nav_tests'))),
      body: terms.isEmpty
          ? Center(child: Text(tr('ts_no_terms')))
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Text(tr('ts_pick_term'), style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                const SizedBox(height: 10),
                for (final t in terms)
                  _BigCard(
                    color: [AppColors.primary, const Color(0xFF0D9488), const Color(0xFF7C3AED)][(t.termNumber - 1) % 3],
                    leading: '${t.termNumber}',
                    title: tr('ts_term_${t.termNumber}'),
                    subtitle: t.isLocked ? tr('ts_term_locked') : (t.isCurrent ? tr('ts_term_current') : ''),
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => TestsClassesScreen(term: t))),
                  ),
              ],
            ),
    );
  }
}

/// Carte large réutilisée par les écrans de navigation de l'onglet.
class _BigCard extends StatelessWidget {
  final Color color;
  final String? leading;
  final IconData? icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _BigCard({
    required this.color,
    this.leading,
    this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE5E9F0)),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8, offset: const Offset(0, 3))],
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
                child: icon != null
                    ? Icon(icon, color: color, size: 28)
                    : Text(leading ?? '', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    if (subtitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(subtitle, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_left, color: Colors.grey.shade500),
            ],
          ),
        ),
      ),
    );
  }
}

/// Choix de la classe pour le trimestre sélectionné.
class TestsClassesScreen extends ConsumerWidget {
  final Term term;
  const TestsClassesScreen({super.key, required this.term});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = ref.watch(trProvider);
    final classes = ref.watch(classesProvider).valueOrNull ?? const <SchoolClass>[];
    return Scaffold(
      appBar: AppBar(
        title: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('ts_pick_class'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Text(tr('ts_term_${term.termNumber}'), style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ]),
      ),
      body: classes.isEmpty
          ? Center(child: Text(tr('no_classes_level')))
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                for (final c in classes)
                  _BigCard(
                    color: kLevels[c.level]?.color ?? AppColors.primary,
                    icon: Icons.groups_2,
                    title: c.name,
                    subtitle: '${c.level} • ${c.studentCount} ${tr('students_count')}',
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => TestKindsScreen(term: term, schoolClass: c))),
                  ),
              ],
            ),
    );
  }
}

/// Trois types d'évaluation : diagnostique, séance d'intégration (devoir), sommative.
class TestKindsScreen extends ConsumerWidget {
  final Term term;
  final SchoolClass schoolClass;
  const TestKindsScreen({super.key, required this.term, required this.schoolClass});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = ref.watch(trProvider);
    const colors = [Color(0xFF0D9488), Color(0xFFEA580C), Color(0xFF7C3AED)];
    return Scaffold(
      appBar: AppBar(
        title: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(schoolClass.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Text(tr('ts_term_${term.termNumber}'), style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          for (var i = 0; i < kTestKinds.length; i++)
            _BigCard(
              color: colors[i],
              icon: kindIcon(kTestKinds[i]),
              title: tr(kindKey(kTestKinds[i])),
              subtitle: '',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TestSportsScreen(term: term, schoolClass: schoolClass, kind: kTestKinds[i]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Choix d'un sport par domaine (un seul sport du domaine physique et un du domaine collectif).
class TestSportsScreen extends ConsumerStatefulWidget {
  final Term term;
  final SchoolClass schoolClass;
  final String kind;
  const TestSportsScreen({super.key, required this.term, required this.schoolClass, required this.kind});

  @override
  ConsumerState<TestSportsScreen> createState() => _TestSportsScreenState();
}

class _TestSportsScreenState extends ConsumerState<TestSportsScreen> {
  Map<String, String> _choices = {};
  Map<String, int> _progress = {};
  int _students = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(testRepositoryProvider);
    final c = widget.schoolClass.id!;
    final t = widget.term.id!;
    final choices = await repo.choices(c, t, widget.kind);
    final progress = await repo.progress(c, t, widget.kind);
    final students = await ref.read(studentsProvider(c).future);
    if (!mounted) return;
    setState(() {
      _choices = choices;
      _progress = progress;
      _students = students.where((s) => !s.isExempt).length;
      _loading = false;
    });
  }

  Future<void> _open(TestSport sport) async {
    final tr = ref.read(trProvider);
    if (!sport.available) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('ts_soon_msg'))));
      return;
    }
    await ref.read(testRepositoryProvider).setChoice(
        widget.schoolClass.id!, widget.term.id!, widget.kind, sport.domain, sport.code);
    setState(() => _choices = {..._choices, sport.domain: sport.code});
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TestEntryScreen(
            schoolClass: widget.schoolClass, term: widget.term, kind: widget.kind, sport: sport),
      ),
    );
    if (mounted) _load();
  }

  Widget _domain(String title, IconData icon, Color color, List<TestSport> sports, String domain) {
    final tr = ref.read(trProvider);
    final chosen = _choices[domain];
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: chosen != null ? color.withOpacity(0.5) : const Color(0xFFE5E9F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
            ),
            child: Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color))),
              if (chosen != null) Icon(Icons.check_circle, color: color, size: 20),
            ]),
          ),
          for (final sp in sports)
            InkWell(
              onTap: () => _open(sp),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Icon(chosen == sp.code ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: sp.available ? color : Colors.grey.shade400, size: 22),
                  const SizedBox(width: 10),
                  Icon(sp.icon, color: sp.available ? Colors.black54 : Colors.grey.shade400, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(tr(sp.trKey),
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: sp.available ? Colors.black87 : Colors.grey.shade500)),
                  ),
                  if (!sp.available)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(8)),
                      child: Text(tr('ts_soon'), style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                    )
                  else if ((_progress[sp.code] ?? 0) > 0)
                    Text('${_progress[sp.code]}/$_students',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_left, color: Colors.grey.shade400),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = ref.watch(trProvider);
    final both = _choices.containsKey(kDomainPhysical) && _choices.containsKey(kDomainCollective);
    return Scaffold(
      appBar: AppBar(
        title: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr(kindKey(widget.kind)), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Text('${widget.schoolClass.name} • ${tr('ts_term_${widget.term.termNumber}')}',
              style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ]),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: both ? const Color(0xFFE8F5E9) : const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: both ? const Color(0xFF81C784) : const Color(0xFFFFCA28)),
                  ),
                  child: Row(children: [
                    Icon(both ? Icons.check_circle : Icons.info_outline,
                        color: both ? AppColors.present : AppColors.orange),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(tr(both ? 'ts_both_chosen' : 'ts_choose_one'),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                    ),
                  ]),
                ),
                _domain(tr('ts_domain_physical'), Icons.directions_run, AppColors.primary, kPhysicalSports, kDomainPhysical),
                _domain(tr('ts_domain_collective'), Icons.groups, const Color(0xFF0D9488), kCollectiveSports, kDomainCollective),
              ],
            ),
    );
  }
}
