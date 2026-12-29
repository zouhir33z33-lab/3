import 'package:sqflite/sqflite.dart';
import 'database_helper.dart';

/// Résultats d'un élève pour un test : essai 1 et essai 2 (null = pas encore saisi,
/// -1 = absent).
class TestResult {
  final int studentId;
  final double? a1;
  final double? a2;
  const TestResult(this.studentId, this.a1, this.a2);

  TestResult withAttempt(int attempt, double? v) =>
      attempt == 1 ? TestResult(studentId, v, a2) : TestResult(studentId, a1, v);
}

class TestRepository {
  /// Sport choisi pour chaque domaine : {'PHYSICAL': 'SPRINT', 'COLLECTIVE': ...}.
  Future<Map<String, String>> choices(int classId, int termId, String kind) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query('test_choices',
        where: 'class_id = ? AND term_id = ? AND kind = ?', whereArgs: [classId, termId, kind]);
    return {for (final r in rows) r['domain'] as String: r['sport'] as String};
  }

  Future<void> setChoice(int classId, int termId, String kind, String domain, String sport) async {
    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      await txn.delete('test_choices',
          where: 'class_id = ? AND term_id = ? AND kind = ? AND domain = ?',
          whereArgs: [classId, termId, kind, domain]);
      await txn.insert('test_choices',
          {'class_id': classId, 'term_id': termId, 'kind': kind, 'domain': domain, 'sport': sport});
    });
  }

  Future<Map<int, TestResult>> results(int classId, int termId, String kind, String sport) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query('test_results',
        where: 'class_id = ? AND term_id = ? AND kind = ? AND sport = ?',
        whereArgs: [classId, termId, kind, sport]);
    return {
      for (final r in rows)
        (r['student_id'] as int): TestResult(
          r['student_id'] as int,
          (r['attempt1'] as num?)?.toDouble(),
          (r['attempt2'] as num?)?.toDouble(),
        ),
    };
  }

  /// Nombre d'élèves ayant au moins l'essai 1 renseigné, par sport.
  Future<Map<String, int>> progress(int classId, int termId, String kind) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.rawQuery(
        'SELECT sport, COUNT(*) AS n FROM test_results '
        'WHERE class_id = ? AND term_id = ? AND kind = ? AND attempt1 IS NOT NULL GROUP BY sport',
        [classId, termId, kind]);
    return {for (final r in rows) r['sport'] as String: (r['n'] as int?) ?? 0};
  }

  /// Enregistre (ou efface si [value] est null) l'essai [attempt] (1 ou 2) d'un élève.
  Future<void> saveAttempt({
    required int classId,
    required int termId,
    required String kind,
    required String sport,
    required int studentId,
    required int attempt,
    required double? value,
  }) async {
    final db = await DatabaseHelper.instance.database;
    final col = attempt == 1 ? 'attempt1' : 'attempt2';
    final existing = await db.query('test_results',
        columns: ['id'],
        where: 'class_id = ? AND term_id = ? AND kind = ? AND sport = ? AND student_id = ?',
        whereArgs: [classId, termId, kind, sport, studentId],
        limit: 1);
    if (existing.isEmpty) {
      if (value == null) return;
      await db.insert('test_results', {
        'class_id': classId,
        'term_id': termId,
        'kind': kind,
        'sport': sport,
        'student_id': studentId,
        col: value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await db.update(
        'test_results',
        {col: value, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    }
  }
}
