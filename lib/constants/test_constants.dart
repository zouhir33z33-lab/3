import 'package:flutter/material.dart';

/// Types d'évaluation de l'onglet « الاختبارات ».
const List<String> kTestKinds = ['DIAG', 'INTEG', 'SUMM'];

String kindKey(String kind) => switch (kind) {
      'DIAG' => 'ts_kind_diag',
      'INTEG' => 'ts_kind_integ',
      _ => 'ts_kind_summ',
    };

IconData kindIcon(String kind) => switch (kind) {
      'DIAG' => Icons.fact_check_outlined,
      'INTEG' => Icons.edit_note,
      _ => Icons.workspace_premium_outlined,
    };

const String kDomainPhysical = 'PHYSICAL';
const String kDomainCollective = 'COLLECTIVE';

/// Un sport proposé dans un domaine.
class TestSport {
  final String code;
  final String domain;
  final String trKey;
  final IconData icon;
  final bool chrono; // saisie par chronomètre (course de vitesse)
  final bool lowerIsBetter; // temps : plus petit = meilleur
  final bool available; // le domaine collectif sera ajouté à l'étape suivante
  final String unitKey; // ts_unit_s / ts_unit_m
  const TestSport(
    this.code,
    this.domain,
    this.trKey,
    this.icon, {
    this.chrono = false,
    this.lowerIsBetter = false,
    this.available = true,
    this.unitKey = 'ts_unit_m',
  });
}

const List<TestSport> kPhysicalSports = [
  TestSport('SPRINT', kDomainPhysical, 'ts_sport_sprint', Icons.directions_run,
      chrono: true, lowerIsBetter: true, unitKey: 'ts_unit_s'),
  TestSport('LONG_JUMP', kDomainPhysical, 'ts_sport_long_jump', Icons.moving),
  TestSport('SHOT_PUT', kDomainPhysical, 'ts_sport_shot_put', Icons.sports_baseball),
];

const List<TestSport> kCollectiveSports = [
  TestSport('HANDBALL', kDomainCollective, 'ts_sport_handball', Icons.sports_handball, available: false),
  TestSport('BASKETBALL', kDomainCollective, 'ts_sport_basketball', Icons.sports_basketball, available: false),
  TestSport('VOLLEYBALL', kDomainCollective, 'ts_sport_volleyball', Icons.sports_volleyball, available: false),
];

TestSport? sportOf(String code) {
  for (final s in [...kPhysicalSports, ...kCollectiveSports]) {
    if (s.code == code) return s;
  }
  return null;
}

/// Valeurs spéciales d'un essai : statut de l'élève à la place d'un résultat.
const double kAbsentValue = -1; // غائب
const double kSickValue = -2; // مريض
const double kNoKitValue = -3; // بدون لباس رياضي
const double kExemptValue = -4; // معفى

bool isStatusValue(double? v) => v != null && v < 0;

String statusKey(double v) => switch (v.round()) {
      -1 => 'ts_st_absent',
      -2 => 'ts_st_sick',
      -3 => 'ts_st_nokit',
      _ => 'ts_st_exempt',
    };

/// Libellé court écrit dans les champs de saisie manuelle (et relu à la saisie).
String statusShort(double v) => switch (v.round()) {
      -1 => 'غ',
      -2 => 'مريض',
      -3 => 'بدون لباس',
      _ => 'معفى',
    };

double? statusFromShort(String t) {
  switch (t.trim()) {
    case 'غ':
    case 'غائب':
      return kAbsentValue;
    case 'مريض':
      return kSickValue;
    case 'بدون لباس':
    case 'بدون لباس رياضي':
      return kNoKitValue;
    case 'معفى':
      return kExemptValue;
  }
  return null;
}

/// « 8.52 » (secondes) ou « 1:05.30 » au-delà d'une minute.
String fmtSeconds(double s) {
  final cs = (s * 100).round();
  final m = cs ~/ 6000;
  final rest = cs - m * 6000;
  final sec = rest ~/ 100;
  final c = rest % 100;
  final cc = c.toString().padLeft(2, '0');
  return m > 0 ? '$m:${sec.toString().padLeft(2, '0')}.$cc' : '$sec.$cc';
}
