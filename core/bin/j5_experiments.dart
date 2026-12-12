/// Goal J5 (Ahmed, 10 December): judges that hold against many Mafia
/// styles. A gym of Mafia styles (seven for tuning, six hidden from all
/// tuning and used only in the final test), judges that keep several
/// styles at once (lib/style_mix.dart), a «مسكتكم» with several
/// confirmations, and tuning on the average over the styles. Everything is
/// measured under the room rules of the app (roles revealed, prison
/// ballot, «مسكتكم» at 99.99%).
///
///   dart run bin/j5_experiments.dart gym <set> <count> <judges,...> [styles,...]
///   dart run bin/j5_experiments.dart fit <style> [matches]
///   dart run bin/j5_experiments.dart hill-codefather <set> <count>
///
/// Hidden styles run only with the flag --final (J5-6).
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/cunning.dart';
import '../lib/judge.dart';
import '../lib/match.dart';
import '../lib/medium.dart';
import '../lib/playable_levels.dart';
import '../lib/reverse_plan.dart';
import '../lib/style_mix.dart';
import '../lib/task2.dart';
import '../lib/task2_judges.dart';
import 'j3_experiments.dart' as j3;
import 'j4_experiments.dart' as j4;
import 'task2_experiments.dart' show startSet;

const outDir = '../results/j5';

void save(String name, List<String> rows) {
  Directory(outDir).createSync(recursive: true);
  File('$outDir/$name').writeAsStringSync('${rows.join('\n')}\n');
}

Map<String, double> readBest(String name) => j3.readBest('../j5/$name');

/// The app's room rules: «مسكتكم» at 99.99% (Ahmed's pick).
const room = NewRules(gotchaThreshold: .9999);

/// The same rules with «مسكتكم» switched off (the hint alone, J5-3).
const roomHintsOnly = NewRules(gotchaThreshold: 2);

// ---------------------------------------------------------------- the gym

class GymStyle {
  final String name, about;
  final bool hidden;

  /// The Mafia's settings; null = the J2 bots (a Mafia that does not plan,
  /// with the J2 village).
  final CunningParams Function()? mafia;

  /// False = on hint days the Mafia vote at random (Task 1 votes).
  final bool smartMafia;

  /// The Mafia never claim and never sacrifice (MafiaSpeech.silent).
  final bool quiet;

  /// Not one of the 13 gym styles (the app's rotation, made of tuning
  /// styles): runs only when asked by name, never in an average.
  final bool extra;

  const GymStyle(
    this.name,
    this.about, {
    this.hidden = false,
    this.mafia,
    this.smartMafia = true,
    this.quiet = false,
    this.extra = false,
  });
}

/// The trained cunning Mafia (J3 settings, where the J4 arms race ended).
CunningParams trained() => j4.mafiaNow();

CunningParams noSacrifice() {
  final m = j3.readBest('../j4/hill_mafia_r1_best.txt');
  return trained().withMafia([for (final n in CunningParams.names) m[n]!]);
}

CunningParams noisy() {
  final v = trained().values;
  return trained().withMafia([v[0], v[1] * 10, v[2] * 10, v[3], v[4], v[5]]);
}

CunningParams herd() {
  final v = trained().values;
  return trained().withMafia([v[0], v[1], v[2], v[3], v[4], .9]);
}

CunningParams appRotation() => trained().withGym(
  rotation: [
    trained(),
    noSacrifice(),
    noisy(),
    trained().withSell(.2),
    trained().withGym(
      members: [trained(), trained().withSell(.2), noSacrifice()],
    ),
  ],
);

final gym = <GymStyle>[
  GymStyle('trained', 'the trained cunning Mafia (J3, J4)', mafia: trained),
  GymStyle(
    'no_sacrifice',
    'the same, never sacrificing a doomed teammate (J4 arms race round 1)',
    mafia: noSacrifice,
  ),
  GymStyle(
    'noisy',
    'its night and day choices ten times more random',
    mafia: noisy,
  ),
  GymStyle(
    'sells_20',
    'each member accuses a living teammate on 20% of its days',
    mafia: () => trained().withSell(.2),
  ),
  GymStyle(
    'random_votes',
    'on hint days the Mafia vote at random (Task 1 votes)',
    mafia: trained,
    smartMafia: false,
  ),
  GymStyle('j2_bots', 'the J2 bots: a smart Mafia that does not plan'),
  GymStyle(
    'mix',
    'one team, three members: trained, sells 20%, no sacrifice',
    mafia: () => trained().withGym(
      members: [trained(), trained().withSell(.2), noSacrifice()],
    ),
  ),
  // The app's bot Mafia (Ahmed, 10 December): each match one of five
  // human-like styles (all five are tuning styles above).
  GymStyle(
    'app_rotation',
    'the app: each match one of trained, no sacrifice, noisy, sells 20%, mix',
    mafia: appRotation,
    extra: true,
  ),
  // Hidden from all tuning (J5-6 only).
  GymStyle(
    'sells_50',
    'each member accuses a living teammate on half of its days',
    hidden: true,
    mafia: () => trained().withSell(.5),
  ),
  GymStyle(
    'always_claims',
    'one member plays a fake Detective and claims every day',
    hidden: true,
    mafia: () => trained().withGym(alwaysClaim: true),
  ),
  GymStyle(
    'quiet',
    'never claims, never sacrifices: accuses its vote intention',
    hidden: true,
    mafia: trained,
    quiet: true,
  ),
  GymStyle(
    'two_cunning_one_noisy',
    'one team: two trained members and one noisy member',
    hidden: true,
    mafia: () => trained().withGym(members: [trained(), trained(), noisy()]),
  ),
  GymStyle(
    'herd',
    'votes together on the innocent the village suspects most (90%)',
    hidden: true,
    mafia: herd,
  ),
  GymStyle(
    'careless',
    'on half of its days a member names a random living player',
    hidden: true,
    mafia: () => trained().withGym(carelessRate: .5),
  ),
];

GymStyle styleNamed(String n) => gym.firstWhere((s) => s.name == n);

/// [o] without the cunning brain (the J2 bots and the J2 village).
Task2Options withoutCunning(Task2Options o) => Task2Options(
  mafiaFollowInnocent: o.mafiaFollowInnocent,
  teammateAdvice: o.teammateAdvice,
  mafiaSpeech: o.mafiaSpeech,
  innocentIgnore: o.innocentIgnore,
  innocentWrongVote: o.innocentWrongVote,
  hardEvidence: o.hardEvidence,
  judge: o.judge,
  newRules: o.newRules,
  judgeAlgo: o.judgeAlgo,
  easy: o.easy,
  judgeWeights: o.judgeWeights,
  openingEveryHint: o.openingEveryHint,
  openingAnnouncement: o.openingAnnouncement,
  smartVotes: o.smartVotes,
  reverse: o.reverse,
  reverseSpeech: o.reverseSpeech,
  assumedFakeClears: o.assumedFakeClears,
  mix: o.mix,
);

// ------------------------------------------------------------- the judges

/// A judge: its level, and its options for a Mafia [cp] (smart or not).
typedef JudgeMaker = Task2Options Function(CunningParams cp, bool smart);

class GymJudge {
  final PlayableLevel level;
  final JudgeMaker make;
  final NewRules rules;
  const GymJudge(this.level, this.make, {this.rules = room});
}

ReverseParams infReverseJ4() =>
    ReverseParams.fromValues([...j4.styleNow(), .05, 1, .0015, 1, 1]);

/// The J5 styles the judge keeps (results/j5/mix_styles.txt, written by
/// `fit`): one learned [ReverseParams] per tuning style.
List<(String, ReverseParams)> mixStyles([String file = 'mix_styles.txt']) {
  final f = File('$outDir/$file');
  if (!f.existsSync()) return const [];
  return [
    for (final line in f.readAsLinesSync())
      if (line.contains('='))
        (
          line.split('=')[0],
          ReverseParams.fromValues([
            for (final x in line.split('=')[1].split(',')) double.parse(x),
          ]),
        ),
  ];
}

/// Knobs of a J5 judge (results/j5/hill_<name>_best.txt, the file its
/// climb writes), with defaults. Until 11 December this read
/// `<name>_best.txt`, a file nobody wrote, so every run after the climb
/// quietly used the defaults; now a missing file is an error unless
/// [mustExist] is false (only the climb itself, which may start fresh).
Map<String, double> knobs(
  String name,
  Map<String, double> defaults, {
  bool mustExist = true,
}) {
  final file = 'hill_${name}_best.txt';
  final best = readBest(file);
  if (best.isEmpty && mustExist) {
    throw StateError('results/j5/$file is missing: run the climb first');
  }
  return {...defaults, ...best};
}

/// Codefather J5's tuned knobs (J5-5).
Map<String, double> cfKnobs() => knobs('codefatherJ5', cfKnobDefaults);

/// The mix Informant J5 was tuned and finally measured with: the five
/// styles with the knobs before Codefather's tuning (minimum stray 0.05,
/// whole-team reading; see results/j5/final_F5.csv).
MixOptions informantMix() => mixFrom(cfKnobDefaults);

const cfKnobDefaults = {
  'scale': 2.0,
  // Every style keeps at least this share of unexplained moves (J4: 0.05).
  'strayFloor': 0.05,
  'memberMix': 0.0,
  'styleCheck': 1.0,
  'oldModelCheck': 1.0,
  // J5-4 (b): each style alone must be this sure of every named player
  // (T3 check on four styles: 0.99 removed the two wrong «مسكتكم» that
  // the plain top ordering let through).
  'styleFloor': 0.99,
};

MixOptions mixFrom(Map<String, double> k, {List<String>? only}) {
  final floor = k['strayFloor']!;
  final styles = [
    for (final (n, p) in mixStyles())
      if (only == null || only.contains(n))
        ReverseParams.fromValues([...p.values]..[6] = max(p.stray, floor)),
  ];
  if (styles.isEmpty) throw StateError('Run fit first (mix_styles.txt)');
  return MixOptions(
    styles: styles,
    prior: [
      for (final (n, _) in mixStyles())
        if (only == null || only.contains(n)) k['prior_$n'] ?? 1,
    ],
    memberMix: k['memberMix']!,
    scale: k['scale']!,
    styleCheck: k['styleCheck']! > 0,
    oldModelCheck: k['oldModelCheck']! > 0,
    styleFloor: k['styleFloor']!,
  );
}

Task2Options codefatherJ4(CunningParams cp, bool smart) {
  final t = j4.cfNow();
  return j3
      .codefather(j3.judgeParams(), cp, smartMafia: smart)
      .copyWith(
        reverse: j4.cfParams(j4.styleNow(), t),
        reverseSpeech: t[3],
        assumedFakeClears: 0,
      );
}

Task2Options codefatherJ5(CunningParams cp, bool smart, {MixOptions? mix}) =>
    codefatherJ4(
      cp,
      smart,
    ).copyWith(reverseSpeech: 0, mix: mix ?? mixFrom(cfKnobs()));

/// Weights from results/j5/<file>, else [fallback] (a weight added later
/// than the file takes the fallback's value).
List<double> bestOr(String file, List<String> names, List<double> fallback) {
  final b = readBest(file);
  return [
    for (var i = 0; i < names.length; i++)
      b[names[i]] ?? (i < fallback.length ? fallback[i] : 0),
  ];
}

/// Scout J5: J4's weights plus the three J5 rules (0 until tuned).
List<double> scoutJ5Weights() => bestOr(
  'hill_scoutJ5_best.txt',
  Easy2Judge.allNames,
  [...j4.scoutJ4(), 0, 0, 0],
);

/// Informant J5: J4's weights until tuned on the gym.
List<double> informantJ5Weights() =>
    bestOr('hill_informantJ5_best.txt', Medium2Judge.names, j4.informantJ4());

Task2Options scoutJ5(CunningParams cp, bool smart, {List<double>? w}) =>
    j3.alt(smart, JudgeAlgo.easy2, w ?? scoutJ5Weights(), cp);

/// Informant J5: everything Codefather J5 gets (the same five styles and
/// trust; Ahmed: «اللي هيتعمل للكود فاذر هوا اللي هيتعمل لل المخبر»),
/// used through its playbook day score; no «مسكتكم». It keeps the mix it
/// was tuned with ([informantMix], chosen on 11 December).
Task2Options informantJ5(
  CunningParams cp,
  bool smart, {
  List<double>? w,
  MixOptions? mix,
}) => j3
    .alt(smart, JudgeAlgo.medium2, w ?? informantJ5Weights(), cp)
    .copyWith(reverse: infReverseJ4(), mix: mix ?? informantMix());

Map<String, GymJudge> judges() => {
  'scout_J5': GymJudge(PlayableLevel.easy, scoutJ5),
  'informant_J5': GymJudge(PlayableLevel.medium, informantJ5),
  // Informant J4's weights with the J5 mix (the planner change alone).
  'informant_J4w_J5mix': GymJudge(
    PlayableLevel.medium,
    (cp, s) => informantJ5(cp, s, w: j4.informantJ4()),
  ),
  'blind': GymJudge(PlayableLevel.dumb, (cp, s) => j3.base(s, cp)),
  // G5: the frozen Task 1 judges, so the experiments screen can show all
  // seven judges over the same 13 styles (they use no tuning).
  'rookie': GymJudge(PlayableLevel.easy, (cp, s) => j3.base(s, cp)),
  'mentor': GymJudge(PlayableLevel.medium, (cp, s) => j3.base(s, cp)),
  'boss': GymJudge(PlayableLevel.hard, (cp, s) => j3.base(s, cp)),
  'scout_J4': GymJudge(
    PlayableLevel.easy,
    (cp, s) => j3.alt(s, JudgeAlgo.easy2, j4.scoutJ4(), cp),
  ),
  'informant_J4': GymJudge(
    PlayableLevel.medium,
    (cp, s) => j3
        .alt(s, JudgeAlgo.medium2, j4.informantJ4(), cp)
        .copyWith(reverse: infReverseJ4()),
  ),
  'codefather_J4': GymJudge(PlayableLevel.hard, codefatherJ4),
  'codefather_J4_hints': GymJudge(
    PlayableLevel.hard,
    codefatherJ4,
    rules: roomHintsOnly,
  ),
  'codefather_J5': GymJudge(PlayableLevel.hard, codefatherJ5),
  'codefather_J5_hints': GymJudge(
    PlayableLevel.hard,
    codefatherJ5,
    rules: roomHintsOnly,
  ),
  // The mix without the confirmations (shows what J5-4 adds).
  'codefather_J5_nochecks': GymJudge(
    PlayableLevel.hard,
    (cp, s) => codefatherJ5(
      cp,
      s,
      mix: mixFrom(cfKnobs()).copyWith(styleCheck: false, oldModelCheck: false),
    ),
  ),
};

/// A judge by name; `cfJ5:knob=value:...` is Codefather J5 with some
/// knobs changed (and `cfJ5h:...` the same with hints only).
GymJudge judgeNamed(String name) {
  final all = judges();
  if (all.containsKey(name)) return all[name]!;
  final parts = name.split(':');
  if (parts.first != 'cfJ5' && parts.first != 'cfJ5h') {
    throw ArgumentError('unknown judge $name');
  }
  final k = {
    ...cfKnobs(),
    for (final kv in parts.skip(1))
      kv.split('=')[0]: double.parse(kv.split('=')[1]),
  };
  return GymJudge(
    PlayableLevel.hard,
    (cp, s) => codefatherJ5(cp, s, mix: mixFrom(k)),
    rules: parts.first == 'cfJ5h' ? roomHintsOnly : room,
  );
}

/// The options of judge [j] against gym style [st].
Task2Options optionsFor(GymJudge j, GymStyle st) {
  final cp = st.mafia?.call() ?? trained();
  var o = j.make(cp, st.smartMafia).copyWith(newRules: j.rules);
  if (st.quiet) o = o.copyWith(mafiaSpeech: MafiaSpeech.silent);
  if (st.mafia == null) o = withoutCunning(o);
  return o;
}

// ---------------------------------------------------------- measuring

/// Runs [work] on every core over [seeds] and sums the integer vectors.
Future<List<int>> parallel(
  List<int> seeds,
  int width,
  List<int> Function(List<int> part) work,
) => j4.parallel(seeds, width, work);

const _width = 15;

/// [matches, village, hints, hints right, first hints, first right,
/// «مسكتكم» matches, wrong matches, accused, jailed, jailed Mafia, sell,
/// bus, careless, claims by Mafia].
List<int> measure(List<int> seeds, PlayableLevel level, Task2Options o) {
  final r = List.filled(_width, 0);
  for (final s in seeds) {
    final m = playLevel(
      s,
      level,
      task2: o,
      onAdviceDetail: (first, ok) {
        r[2]++;
        if (ok) r[3]++;
        if (first) {
          r[4]++;
          if (ok) r[5]++;
        }
      },
      onGotcha: (round, accused, mafia) {
        r[6]++;
        if (mafia.any((x) => !x)) r[7]++;
      },
      onPrison: (accused, jailed, jailedMafia) {
        r[8] += accused;
        r[9] += jailed;
        r[10] += jailedMafia;
      },
      onTactics: (t) {
        r[11] += t['sell'] ?? 0;
        r[12] += t['bus'] ?? 0;
        r[13] += t['careless'] ?? 0;
        r[14] += (t['frame'] ?? 0) + (t['counter'] ?? 0);
      },
    );
    r[0]++;
    if (m.outcome == Outcome.village) r[1]++;
  }
  return r;
}

String pct(int x, int n) => n == 0 ? '' : (100 * x / n).toStringAsFixed(2);

const gymHeader =
    'style,hidden,judge,matches,village_pct,margin95,hint_pct,'
    'first_hint_pct,gotcha_pct,wrong_matches,innocents_jailed,accused,'
    'jailed,sell,bus,careless,mafia_claims,seconds';

Future<(String, double)> gymRow(
  GymStyle st,
  String name,
  GymJudge j,
  List<int> seeds,
) async {
  final w = Stopwatch()..start();
  final r = await parallel(
    seeds,
    _width,
    (part) => measure(part, j.level, optionsFor(j, st)),
  );
  final village = 100 * r[1] / r[0];
  return (
    [
      st.name,
      st.hidden ? 1 : 0,
      name,
      r[0],
      pct(r[1], r[0]),
      j4.margin(r[1], r[0]),
      pct(r[3], r[2]),
      pct(r[5], r[4]),
      pct(r[6], r[0]),
      r[7],
      r[9] - r[10],
      r[8],
      r[9],
      r[11],
      r[12],
      r[13],
      r[14],
      w.elapsed.inSeconds,
    ].join(','),
    village,
  );
}

/// J5-1 / J5-6: every judge against every style. Hidden styles only with
/// [finalTest].
Future<void> gymTable(
  String set,
  int count,
  List<String> judgeNames,
  List<String> only, {
  bool finalTest = false,
  String tag = '',
}) async {
  final seeds = startSet(set, count);
  final rows = [gymHeader];
  final avg = <String, List<double>>{};
  final avgHidden = <String, List<double>>{};
  final file = 'gym_${set}_$count${tag.isEmpty ? '' : '_$tag'}.csv';
  for (final st in gym) {
    if (st.hidden && !finalTest) continue;
    if (only.isNotEmpty && !only.contains(st.name)) continue;
    if (st.extra && !only.contains(st.name)) continue;
    for (final n in judgeNames) {
      final (row, v) = await gymRow(st, n, judgeNamed(n), seeds);
      rows.add(row);
      print(row);
      if (!st.extra) {
        (st.hidden ? avgHidden : avg).putIfAbsent(n, () => []).add(v);
      }
      save(file, rows);
    }
  }
  for (final n in judgeNames) {
    for (final (label, m) in [('tuning', avg), ('hidden', avgHidden)]) {
      final v = m[n];
      if (v == null || v.isEmpty) continue;
      final a = v.reduce((x, y) => x + y) / v.length;
      rows.add(
        '#average_$label,,$n,${v.length} styles,${a.toStringAsFixed(2)}',
      );
      print(rows.last);
    }
  }
  save(file, rows);
}

// ------------------------------------------------------- J5-2 style fit

/// Matches for the style fit: half in the Blind level, half in the Hard
/// level with Codefather J4 (as J4's fit), under the room rules, with the
/// real team known after each match. A worker isolate plays its share once
/// and keeps the public events and the village's notes, so each guess is
/// scored without replaying.
class _FitMatch {
  final List<Event> pub;
  final List<int> team;
  final bool hard;
  final Map<String, Map<int, double>> notes = {};
  _FitMatch(this.pub, this.team, this.hard);
}

const fitNames = [
  'threat',
  'nightTemp',
  'dayTemp',
  'claimCost',
  'busRate',
  'focusRate',
  'sellRate',
  'stray',
];

/// [night log-likelihood, day log-likelihood] of [ms] under guess [v].
List<double> fitLogLik(List<_FitMatch> ms, List<double> v) {
  final village = trained();
  final guess = ReverseParams(
    threat: v[0],
    nightTemp: v[1],
    dayTemp: v[2],
    claimCost: v[3],
    busRate: v[4],
    focusRate: v[5],
    sellRate: v[6],
    stray: 0,
  );
  final s = v[7];
  var night = 0.0, day = 0.0;
  for (final m in ms) {
    final planner = ReversePlanner(
      guess,
      village,
      clearsThroughDay: m.hard ? 3 : null,
      revealRoles: true,
      sharedNotes: m.notes,
    );
    for (final (kind, pr, u) in planner.explainMafia(m.pub, m.team)) {
      final l = log((1 - s) * pr + s * u);
      if (kind == 'night') {
        night += l;
      } else {
        day += l;
      }
    }
  }
  return [night, day];
}

void _fitWorker((SendPort, String, List<int>) init) {
  final (toMain, styleName, seeds) = init;
  final inbox = ReceivePort();
  final st = styleNamed(styleName);
  final js = judges();
  final ms = <_FitMatch>[];
  for (var i = 0; i < seeds.length; i++) {
    final hard = i.isOdd;
    final j = js[hard ? 'codefather_J4' : 'blind']!;
    final m = playLevel(seeds[i], j.level, task2: optionsFor(j, st));
    final team = [
      for (final s in m.roles.keys)
        if (m.roles[s] == Role.mafia) s,
    ]..sort();
    ms.add(_FitMatch(m.publicEvents.toList(), team, hard));
  }
  toMain.send(inbox.sendPort);
  inbox.listen((msg) {
    if (msg is List<double>) {
      toMain.send(fitLogLik(ms, msg));
    } else {
      inbox.close();
    }
  });
}

class FitPool {
  final List<SendPort> _to = [];
  final _replies = StreamController<Object?>.broadcast();
  late final ReceivePort _inbox;

  static Future<FitPool> start(String style, List<int> seeds) async {
    final pool = FitPool();
    pool._inbox = ReceivePort();
    pool._inbox.listen(pool._replies.add);
    final cores = Platform.numberOfProcessors;
    final chunk = (seeds.length / cores).ceil();
    var n = 0;
    for (var i = 0; i < seeds.length; i += chunk) {
      await Isolate.spawn(_fitWorker, (
        pool._inbox.sendPort,
        style,
        seeds.sublist(i, min(i + chunk, seeds.length)),
      ));
      n++;
    }
    final ports = await pool._replies.stream.take(n).toList();
    pool._to.addAll(ports.cast<SendPort>());
    return pool;
  }

  Future<List<double>> eval(List<double> v) async {
    final answers = _replies.stream.take(_to.length).toList();
    for (final p in _to) {
      p.send(v);
    }
    final r = [0.0, 0.0];
    for (final a in await answers) {
      final x = a as List<double>;
      r[0] += x[0];
      r[1] += x[1];
    }
    return r;
  }

  void stop() {
    for (final p in _to) {
      p.send('quit');
    }
    _inbox.close();
  }
}

/// J5-2: the judge learns the style of one tuning style by maximum
/// likelihood (coordinate search, coarse then fine), starting from the
/// style J4 learned. Night guesses are judged by the night part, day
/// guesses by the day part, the stray share by both.
Future<List<double>> fitStyle(String style, int matches) async {
  final st = styleNamed(style);
  if (st.hidden) throw StateError('$style is hidden from tuning');
  // Training starts: set T3 after the first 4,000 (the tuning starts).
  final seeds = startSet('T3', 4000 + matches).sublist(4000);
  final pool = await FitPool.start(style, seeds);
  var v = [...j4.styleNow(), .02, .05];
  var cur = await pool.eval(v);
  double score(List<double> r, int i) =>
      i < 2 ? r[0] : (i < 7 ? r[1] : r[0] + r[1]);
  final rows = ['step,param,value,night_ll,day_ll'];
  rows.add(
    '0,start,,${cur[0].toStringAsFixed(1)},${cur[1].toStringAsFixed(1)}',
  );
  print('$style: ${rows.last}');
  var step = 0;
  for (final fine in [false, true]) {
    var improved = true;
    var rounds = 0;
    while (improved && rounds++ < 6) {
      improved = false;
      for (var i = 0; i < fitNames.length; i++) {
        final rate = i >= 4 && i <= 6;
        final moves = rate
            ? [
                for (final d in fine ? [.02, -.02] : [.1, -.1]) v[i] + d,
              ]
            : [
                for (final f in fine ? [1.25, .8] : [2.0, .5]) v[i] * f,
              ];
        for (final raw in moves) {
          final x = rate
              ? raw.clamp(0.0, i == 6 ? .9 : 1.0)
              : (i == 7 ? raw.clamp(.001, .9) : raw);
          if (x == v[i]) continue;
          final cand = [...v]..[i] = double.parse(x.toStringAsFixed(4));
          final r = await pool.eval(cand);
          if (score(r, i) > score(cur, i) + .5) {
            v = cand;
            cur = r;
            improved = true;
            rows.add(
              '${++step},${fitNames[i]},${v[i]},'
              '${cur[0].toStringAsFixed(1)},${cur[1].toStringAsFixed(1)}',
            );
            print('$style: ${rows.last}');
          }
        }
      }
    }
  }
  pool.stop();
  save('fit_${style}_$matches.csv', rows);
  return v;
}

/// Fits every tuning style that defines its own behaviour and writes
/// results/j5/mix_styles.txt (one line per style: name=12 ReverseParams
/// values). random_votes and mix are left out: random_votes differs only
/// on hint days (which the model does not read), and a mixed team is read
/// by the member mix of the styles.
Future<void> fitAll(List<String> styles, int matches) async {
  final lines = <String>[
    for (final (n, p) in mixStyles())
      if (!styles.contains(n)) '$n=${p.values.join(',')}',
  ];
  for (final s in styles) {
    final v = await fitStyle(s, matches);
    final p = ReverseParams(
      threat: v[0],
      nightTemp: v[1],
      dayTemp: v[2],
      claimCost: v[3],
      busRate: v[4],
      focusRate: v[5],
      sellRate: v[6],
      stray: v[7],
      scale: 1,
      noise: .0015,
    );
    lines.add('$s=${p.values.join(',')}');
    final order = ['trained', 'no_sacrifice', 'noisy', 'sells_20', 'j2_bots'];
    lines.sort((a, b) {
      int at(String l) {
        final i = order.indexOf(l.split('=')[0]);
        return i < 0 ? 99 : i;
      }

      return at(a).compareTo(at(b));
    });
    save('mix_styles.txt', lines);
    print('saved $s: ${p.values}');
  }
}

// ------------------------------------------------------ J5-5 tuning

/// Coordinate climbing (as J4's coordClimb), files in results/j5.
Future<List<double>> coordClimb(
  String name,
  List<String> names,
  List<double> start,
  List<double> Function(int i, double v) moves,
  Future<double> Function(List<double>) score,
  double minGain,
  String set,
  int count, {
  int maxSweeps = 4,
}) async {
  var v = [...start];
  var best = await score(v);
  final rows = [
    'sweep,move,score,${names.join(',')}',
    '0,start,$best,${v.join(',')}',
  ];
  print(rows.last);
  void write() {
    save('hill_${name}_${set}_$count.csv', rows);
    save('hill_${name}_best.txt', [
      for (var k = 0; k < v.length; k++) '${names[k]}=${v[k]}',
    ]);
  }

  for (var sweep = 1; sweep <= maxSweeps; sweep++) {
    var changed = false;
    for (var i = 0; i < v.length; i++) {
      List<double>? bestV;
      var bestScore = best;
      for (final x in moves(i, v[i])) {
        if (x == v[i]) continue;
        final cand = [...v]..[i] = x;
        final sc = await score(cand);
        print('  try ${names[i]}=$x: ${sc.toStringAsFixed(3)}');
        if (sc > bestScore) {
          bestScore = sc;
          bestV = cand;
        }
      }
      if (bestV != null && bestScore - best >= minGain) {
        v = bestV;
        best = bestScore;
        changed = true;
        rows.add('$sweep,${names[i]}=${v[i]},$best,${v.join(',')}');
        print(rows.last);
        write();
      }
    }
    if (!changed) break;
  }
  rows.add('end,,$best,${v.join(',')}');
  write();
  return v;
}

/// The tuning objective: the average village win % over the tuning
/// styles, with 100 points off per match in which «مسكتكم» accused an
/// innocent (so only settings with no wrong «مسكتكم» can win).
Future<double> gymScore(List<int> seeds, GymJudge j, {String? log}) async {
  var sum = 0.0, wrong = 0, n = 0;
  final parts = <String>[];
  for (final st in gym.where((s) => !s.hidden && !s.extra)) {
    final r = await parallel(
      seeds,
      _width,
      (part) => measure(part, j.level, optionsFor(j, st)),
    );
    final v = 100 * r[1] / r[0];
    sum += v;
    wrong += r[7];
    n++;
    parts.add(
      '${st.name} ${v.toStringAsFixed(1)}${r[7] > 0 ? ' wrong ${r[7]}' : ''}',
    );
  }
  final avg = sum / n;
  print('    ${parts.join(' | ')} -> avg ${avg.toStringAsFixed(2)}');
  return avg - 100 * wrong;
}

List<double> mul(double v, double f, {double lo = 0, double hi = 1e9}) => [
  for (final x in [v * f, v / f])
    if (x >= lo && x <= hi) double.parse(x.toStringAsPrecision(4)),
];

List<double> add(double v, double d, {double lo = 0, double hi = 1}) => [
  for (final x in [v + d, v - d])
    if (x >= lo - 1e-9 && x <= hi + 1e-9)
      double.parse(x.clamp(lo, hi).toStringAsFixed(3)),
];

/// J5-5: Codefather J5's knobs (scale, member mix, trust in each style)
/// on the average over the tuning styles.
Future<void> hillCodefather(
  String set,
  int count, {
  bool priors = false,
}) async {
  final seeds = startSet(set, count);
  final styles = [for (final (n, _) in mixStyles()) n];
  final names = [
    'scale',
    'strayFloor',
    'memberMix',
    'styleFloor',
    if (priors)
      for (final n in styles) 'prior_$n',
  ];
  final k = knobs('codefatherJ5', cfKnobDefaults, mustExist: false);
  final start = [for (final n in names) k[n] ?? 1.0];
  Map<String, double> toKnobs(List<double> v) => {
    ...k,
    for (var i = 0; i < names.length; i++) names[i]: v[i],
  };
  await coordClimb(
    'codefatherJ5',
    names,
    start,
    (i, v) => switch (i) {
      0 => mul(v, 1.5, lo: .5, hi: 6),
      1 => mul(v, 2, lo: .001, hi: .4),
      2 => add(v, .25),
      3 => [
        for (final x in const [.95, .99, .999])
          if (x != v) x,
      ],
      _ => mul(v, 4, lo: 1 / 64, hi: 64),
    },
    (x) => gymScore(
      seeds,
      GymJudge(
        PlayableLevel.hard,
        (cp, s) => codefatherJ5(cp, s, mix: mixFrom(toKnobs(x))),
      ),
    ),
    .3,
    set,
    count,
  );
}

/// J5-5: Informant J5's weights on the average over the tuning styles
/// (the weights that matter most; moves ±1 and ±3).
Future<void> hillInformant(String set, int count) async {
  final seeds = startSet(set, count);
  const moved = [0, 2, 3, 5, 6, 7, 12];
  final w0 = informantJ5Weights();
  await coordClimb(
    'informantJ5',
    [for (final i in moved) Medium2Judge.names[i]],
    [for (final i in moved) w0[i]],
    (i, v) => [v + 1, v - 1, v + 3, v - 3],
    (x) {
      final w = [...w0];
      for (var k = 0; k < moved.length; k++) {
        w[moved[k]] = x[k];
      }
      return gymScore(
        seeds,
        GymJudge(PlayableLevel.medium, (cp, s) => informantJ5(cp, s, w: w)),
      );
    },
    .3,
    set,
    count,
  );
  // Keep every weight in the best file (the climb wrote only the moved).
  final best = readBest('hill_informantJ5_best.txt');
  save('hill_informantJ5_best.txt', [
    for (var i = 0; i < Medium2Judge.names.length; i++)
      '${Medium2Judge.names[i]}=${best[Medium2Judge.names[i]] ?? w0[i]}',
  ]);
}

/// J5-5: Scout J5's weights (J4's ten and the three J5 rules).
Future<void> hillScout(String set, int count) async {
  final seeds = startSet(set, count);
  await coordClimb(
    'scoutJ5',
    Easy2Judge.allNames,
    scoutJ5Weights(),
    (i, v) => [v + 1, v - 1, v + 4, v - 4],
    (x) => gymScore(
      seeds,
      GymJudge(PlayableLevel.easy, (cp, s) => scoutJ5(cp, s, w: x)),
    ),
    .3,
    set,
    count,
  );
}

/// Debug: every wrong «مسكتكم» of [judge] against [style] on [seeds],
/// with what each style alone and the old model said that day.
Future<void> wrong(String style, String set, int count, String judge) async {
  final st = styleNamed(style);
  final j = judgeNamed(judge);
  final seeds = startSet(set, count);
  final hits = await parallel(seeds, count, (part) {
    final r = List.filled(count, 0);
    for (final s in part) {
      playLevel(
        s,
        j.level,
        task2: optionsFor(j, st),
        onGotcha: (round, accused, mafia) {
          if (mafia.any((x) => !x)) r[seeds.indexOf(s)] = 1;
        },
      );
    }
    return r;
  });
  for (var i = 0; i < count; i++) {
    if (hits[i] == 0) continue;
    final s = seeds[i];
    final o = optionsFor(j, st);
    final m = playLevel(s, j.level, task2: o);
    final mafia = [
      for (final x in m.roles.keys)
        if (m.roles[x] == Role.mafia) x,
    ]..sort();
    final pub = m.publicEvents.toList();
    final at = pub.indexWhere((e) => e.type == 'CODEFATHER_ANNOUNCE');
    final before = pub.sublist(0, at);
    final round = pub[at].round;
    print('seed $s (#$i) round $round mafia $mafia ${pub[at].note}');
    final living =
        m.roles.keys
            .where(
              (x) => !before.any(
                (e) =>
                    e.target == x &&
                    (e.type == 'DEATH_ANNOUNCE' ||
                        e.type == 'ELIMINATE' ||
                        e.type == 'JAIL'),
              ),
            )
            .toList()
          ..sort();
    final feasible = MediumJudge(15, 3).feasible(before);
    final mix = StyleMix(
      o.mix!,
      o.cunning ?? trained(),
      clearsThroughDay: 3,
      revealRoles: true,
    );
    final sc = mix.scores(before, feasible);
    String show(List<double> x) => [
      for (final id in living)
        if (x[id] > .05) '$id:${x[id].toStringAsFixed(4)}',
    ].join(' ');
    print('  mix   ${show(sc)}');
    final names = [for (final (n, _) in mixStyles()) n];
    for (var k = 0; k < mix.componentScores.length; k++) {
      print('  ${names[k].padRight(13)} ${show(mix.componentScores[k])}');
    }
    // Parts of the top teams and the real one, per style.
    final (logs, _) = mix.teamLogs(before, feasible);
    final order = [for (var t = 0; t < feasible.length; t++) t]
      ..sort((x, y) => logs[y].compareTo(logs[x]));
    final show2 = {
      ...order.take(3),
      feasible.indexWhere((t) => (t..sort()).join() == mafia.join()),
    };
    final innocent = mix.parts.first.innocentPart();
    for (final t in show2) {
      if (t < 0) continue;
      final team = feasible[t];
      print(
        '  team $team mixed ${logs[t].toStringAsFixed(2)} det ${mix.parts.first.detectivePart(team).toStringAsFixed(2)}',
      );
      for (var k = 0; k < mix.parts.length; k++) {
        final q = mix.parts[k];
        final members = [
          for (final x in team)
            '$x:${(q.memberPart(team, x) - innocent[x]!).toStringAsFixed(2)}',
        ];
        print(
          '    ${names[k].padRight(13)} night ${q.nightPart(team).toStringAsFixed(2)} day ${members.join(' ')}',
        );
      }
    }
    for (final e in before) {
      if (e.phase == 'DAY' &&
          (e.actor == 6 || e.actor == 9) &&
          e.type != 'VOTE') {
        print(
          '    r${e.round} ${e.type} ${e.actor} -> ${e.target} ${e.result ?? ""}',
        );
      }
    }
    for (final e in before) {
      if (e.phase == 'DAY' &&
          (e.type == 'ACCUSE' || e.type == 'CLAIM_CHECK' || e.type == 'VOTE') &&
          (mafia.contains(e.actor) || mafia.contains(e.target))) {
        print(
          '    r${e.round} ${e.type} ${e.actor}${mafia.contains(e.actor) ? "M" : ""} -> '
          '${e.target}${mafia.contains(e.target) ? "M" : ""} ${e.result ?? ""}',
        );
      }
      if (e.type == 'DEATH_ANNOUNCE' ||
          e.type == 'ROLE_REVEAL' ||
          e.type == 'ASK_CODEFATHER') {
        print('    r${e.round} ${e.type} ${e.target} ${e.result ?? ""}');
      }
    }
  }
}

/// J5-6: the final test on [set] with the stopping rule Ahmed chose
/// («نشغل الماتشات لحد ما يبدا الرقم يثبت ونوقف»): every row (style ×
/// judge) plays batches of 1,000 starts (the same starts for every row)
/// and stops when it has at least [minRun] matches and its 95% margin is
/// at most [margin] points, or at [maxRun]. Codefather J5's rows need at
/// least [minGotcha] matches, so «no innocent accused» rests on enough
/// matches. The rule looks only at the margin, never at the value.
Future<void> runFinal(
  String set, {
  List<String> judgeNames = const [
    'blind',
    'scout_J4',
    'scout_J5',
    'informant_J4',
    'informant_J5',
    'codefather_J4',
    'codefather_J5',
    'codefather_J5_hints',
  ],
  List<String> only = const [],
  String tag = '',
  int batch = 1000,
  int minRun = 2000,
  int minGotcha = 5000,
  int maxRun = 10000,
  double margin = 1.5,
}) async {
  final seeds = startSet(set, maxRun);
  final rows = ['$gymHeader,stopped_because'];
  final avg = <String, List<double>>{};
  final avgHidden = <String, List<double>>{};
  final file = 'final_$set${tag.isEmpty ? '' : '_$tag'}.csv';
  for (final st in gym) {
    if (only.isNotEmpty && !only.contains(st.name)) continue;
    if (st.extra) continue;
    for (final n in judgeNames) {
      final j = judgeNamed(n);
      final need = n.startsWith('codefather_J5') && !n.endsWith('_hints')
          ? minGotcha
          : minRun;
      final w = Stopwatch()..start();
      final r = List.filled(_width, 0);
      var reason = 'max';
      for (var at = 0; at < maxRun; at += batch) {
        final part = seeds.sublist(at, at + batch);
        final b = await parallel(
          part,
          _width,
          (x) => measure(x, j.level, optionsFor(j, st)),
        );
        for (var i = 0; i < _width; i++) {
          r[i] += b[i];
        }
        final m = double.parse(j4.margin(r[1], r[0]));
        if (r[0] >= need && m <= margin) {
          reason = 'margin';
          break;
        }
      }
      final v = 100 * r[1] / r[0];
      rows.add(
        [
          st.name,
          st.hidden ? 1 : 0,
          n,
          r[0],
          pct(r[1], r[0]),
          j4.margin(r[1], r[0]),
          pct(r[3], r[2]),
          pct(r[5], r[4]),
          pct(r[6], r[0]),
          r[7],
          r[9] - r[10],
          r[8],
          r[9],
          r[11],
          r[12],
          r[13],
          r[14],
          w.elapsed.inSeconds,
          reason,
        ].join(','),
      );
      print(rows.last);
      (st.hidden ? avgHidden : avg).putIfAbsent(n, () => []).add(v);
      save(file, rows);
    }
  }
  for (final n in judgeNames) {
    for (final (label, m) in [('tuning', avg), ('hidden', avgHidden)]) {
      final v = m[n];
      if (v == null || v.isEmpty) continue;
      final a = v.reduce((x, y) => x + y) / v.length;
      rows.add(
        '#average_$label,,$n,${v.length} styles,${a.toStringAsFixed(2)}',
      );
      print(rows.last);
    }
    final all = [...?avg[n], ...?avgHidden[n]];
    if (all.isNotEmpty) {
      final a = all.reduce((x, y) => x + y) / all.length;
      rows.add('#average_all,,$n,${all.length} styles,${a.toStringAsFixed(2)}');
      print(rows.last);
    }
  }
  save(file, rows);
}

Future<void> main(List<String> args) async {
  final finalTest = args.contains('--final');
  String opt(String name) =>
      args
          .firstWhere((x) => x.startsWith('--$name='), orElse: () => '')
          .split('=')
          .lastOrNull ??
      '';
  final a = args.where((x) => !x.startsWith('--')).toList();
  switch (a[0]) {
    case 'gym':
      return gymTable(
        a[1],
        int.parse(a[2]),
        a[3].split(','),
        a.length > 4 ? a[4].split(',') : const [],
        finalTest: finalTest,
        tag:
            args
                .firstWhere((x) => x.startsWith('--tag='), orElse: () => '')
                .split('=')
                .lastOrNull ??
            '',
      );
    case 'final':
      if (!finalTest) throw StateError('the final test needs --final');
      return runFinal(
        a[1],
        only: a.length > 2 ? a[2].split(',') : const [],
        tag: opt('tag'),
        judgeNames: opt('judges').isEmpty
            ? const [
                'blind',
                'scout_J4',
                'scout_J5',
                'informant_J4',
                'informant_J5',
                'codefather_J4',
                'codefather_J5',
                'codefather_J5_hints',
              ]
            : opt('judges').split(','),
      );
    case 'hill-codefather':
      return hillCodefather(
        a[1],
        int.parse(a[2]),
        priors: a.length > 3 && a[3] == 'priors',
      );
    case 'hill-informant':
      return hillInformant(a[1], int.parse(a[2]));
    case 'wrong':
      return wrong(a[1], a[2], int.parse(a[3]), a[4]);
    case 'hill-scout':
      return hillScout(a[1], int.parse(a[2]));
    case 'fit':
      return fitAll(a[1].split(','), a.length > 2 ? int.parse(a[2]) : 600);
    default:
      throw ArgumentError('unknown command ${a[0]}');
  }
}
