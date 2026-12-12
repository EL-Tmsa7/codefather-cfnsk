import 'package:codefather_core/event_labels.dart';
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/live_experiment.dart' as live;
import 'package:codefather_core/match.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/kit.dart';
import 'experiments_data.dart';

/// Goal G5: the experiments screen. Three tabs:
///  1. the saved final numbers of the seven judges (Goal J5, unseen starts),
///  2. a small live run of one judge,
///  3. one replayed match with the judge's suspicion of every player.
/// The first tab is the same table as the report; the live run is a small
/// sample and always says how many matches it ran.
class ExperimentsScreen extends StatelessWidget {
  const ExperimentsScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: CfPage(
      title: 'التجارب',
      dim: .75,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'الأرقام المحفوظة'),
              Tab(text: 'تجربة حيّة'),
              Tab(text: 'ماتش وشك القاضي'),
            ],
          ),
          Expanded(
            child: const TabBarView(
              children: [SavedTable(), LiveRunTab(), ReplayTab()],
            ),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------- names

/// Short Arabic name and one line about each of the 13 Mafia styles.
const styleNames = <String, (String, String)>{
  'trained': ('مدرَّبة', 'المافيا المخادعة المدرَّبة (J3 وJ4)'),
  'no_sacrifice': ('بلا تضحية', 'نفسها لكن مش بتضحّي بزميل خلاص خسران'),
  'noisy': ('عشوائية', 'اختياراتها بالليل والنهار أعشوائي ١٠ أضعاف'),
  'sells_20': ('تبيع ٢٠٪', 'كل عضو بيتّهم زميله ٢٠٪ من الأيام'),
  'random_votes': ('تصويت عشوائي', 'في أيام التلميح المافيا بتصوّت عشوائي'),
  'j2_bots': ('بوتات J2', 'مافيا ذكية بتتّبع التلميح من غير تخطيط'),
  'mix': ('فريق مخلوط', 'فريق واحد: مدرَّب + بيبيع ٢٠٪ + بلا تضحية'),
  'sells_50': ('تبيع ٥٠٪', 'كل عضو بيتّهم زميله نص الأيام (مخفية)'),
  'always_claims': ('محقق مزيّف', 'عضو بيمثّل المحقق ويعلن كل يوم (مخفية)'),
  'quiet': ('ساكتة', 'مبتعلنش ومبتضحّيش (مخفية)'),
  'two_cunning_one_noisy': (
    '٢ مخادع + ١ عشوائي',
    'فريق فيه اتنين مدرَّبين وواحد عشوائي (مخفية)',
  ),
  'herd': ('قطيع', 'كلهم بيصوّتوا على البريء الأكتر شكاً (مخفية)'),
  'careless': ('مهملة', 'نص الأيام عضو بيسمّي لاعب عشوائي (مخفية)'),
};

/// (table key, Arabic label, in the game).
const _rows = <(String, String, bool)>[
  ('blind', 'الأعمى (مقياس)', false),
  ('rookie', 'الصبي', false),
  ('mentor', 'المعلّم', false),
  ('boss', 'الكبير', false),
  ('scout_J4', 'الكشّاف J4', false),
  ('scout_J5', 'الكشّاف', true),
  ('informant_J4', 'المخبر J4', false),
  ('informant_J5', 'المخبر', true),
  ('codefather_J4', 'الكود فاذر J4', false),
  ('codefather_J5', 'الكود فاذر', true),
  ('codefather_J5_hints', 'الكود فاذر (تلميح بس)', false),
];

/// The saved row that belongs to a judge of the game or the baselines.
String savedKey(JudgeId j) => switch (j) {
  JudgeId.blind => 'blind',
  JudgeId.rookie => 'rookie',
  JudgeId.mentor => 'mentor',
  JudgeId.boss => 'boss',
  JudgeId.scout => 'scout_J5',
  JudgeId.informant => 'informant_J5',
  JudgeId.codefather => 'codefather_J5',
};

String judgeLabel(JudgeId j) => j.baseline ? '${j.arabic} (مقياس)' : j.arabic;

String pct(num x) => '${x.toStringAsFixed(1)}%';

/// Keeps a number expression (such as "95.0% ± 9.6") in reading order
/// inside Arabic text.
String ltr(String s) => '\u2066$s\u2069';

// ----------------------------------------------------------- tab 1: table

class SavedTable extends StatelessWidget {
  const SavedTable({super.key});

  @override
  Widget build(BuildContext context) {
    const cell = TextStyle(fontSize: 14);
    const head = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: CfColors.softGold,
    );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Panel(
          padding: const EdgeInsets.all(14),
          child: const Text(
            'نسبة فوز القرية لكل قاضي ضد ١٣ أسلوب مافيا، على بدايات جديدة '
            'ما اتضبطش عليها حاجة (المجموعة F5). الأرقام دي هي نفس أرقام '
            'التقرير (J5)، والصبي والمعلّم والكبير اتقاسوا هنا على نفس '
            'البدايات. الصفوف اللي عليها «في اللعبة» هي قضاة اللعبة.',
            style: TextStyle(height: 1.6),
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              key: const Key('saved-table'),
              headingRowHeight: 64,
              dataRowMinHeight: 38,
              dataRowMaxHeight: 44,
              columnSpacing: 18,
              columns: [
                const DataColumn(label: Text('القاضي', style: head)),
                const DataColumn(
                  numeric: true,
                  label: Text('متوسط\nالـ١٣', style: head),
                ),
                const DataColumn(
                  numeric: true,
                  label: Text('متوسط\nالضبط (٧)', style: head),
                ),
                const DataColumn(
                  numeric: true,
                  label: Text('متوسط\nالمخفية (٦)', style: head),
                ),
                for (final (s, hidden) in savedStyles)
                  DataColumn(
                    numeric: true,
                    label: SizedBox(
                      width: 70,
                      child: Text(
                        styleNames[s]!.$1,
                        style: head.copyWith(
                          color: hidden ? CfColors.brightRed : null,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
              rows: [
                for (final (key, label, inGame) in _rows)
                  DataRow(
                    color: inGame
                        ? WidgetStatePropertyAll(
                            CfColors.red.withValues(alpha: .25),
                          )
                        : null,
                    cells: [
                      DataCell(
                        Text(
                          inGame ? '$label · في اللعبة' : label,
                          style: cell.copyWith(
                            fontWeight: inGame ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                      for (final a in savedAverages[key]!)
                        DataCell(Text(pct(a), style: cell)),
                      for (final r in savedPerStyle[key]!)
                        DataCell(
                          Tooltip(
                            message:
                                '${r[0]}% ± ${r[1]} من ${r[2].toInt()} ماتش',
                            child: Text(pct(r[0]), style: cell),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PanelTitle('إيه هي الأساليب'),
              const Text(
                'الأحمر = أساليب مخفية: ما اتضبطش عليها أي قاضي، واتقاست مرة '
                'واحدة في الاختبار الأخير. الرقم بيتغيّر ±١–١٫٥ نقطة حسب عدد '
                'الماتشات (تحوم فوقه تشوف الهامش).',
                style: TextStyle(color: CfColors.muted, height: 1.5),
              ),
              const SizedBox(height: 8),
              for (final (s, _) in savedStyles)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('• ${styleNames[s]!.$1}: ${styleNames[s]!.$2}'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------ tab 2: live run

class LiveRunTab extends StatefulWidget {
  /// Matches per step; the screen lets the UI breathe between steps.
  final int step;
  const LiveRunTab({super.key, this.step = 5});

  @override
  State<LiveRunTab> createState() => _LiveRunTabState();
}

class _LiveRunTabState extends State<LiveRunTab> {
  final seed = TextEditingController(text: '42');
  var judge = JudgeId.codefather;
  var count = 50;
  var running = false;
  var cancel = false;
  int done = 0;
  live.LiveResult? result;
  JudgeId? resultJudge;
  int? resultSeed;
  Stopwatch? clock;

  @override
  void dispose() {
    cancel = true;
    seed.dispose();
    super.dispose();
  }

  Future<void> run() async {
    final start = int.tryParse(seed.text.trim());
    if (start == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب رقم بداية صحيح.')));
      return;
    }
    final j = judge;
    final total = count;
    setState(() {
      running = true;
      cancel = false;
      done = 0;
      result = null;
      resultJudge = j;
      resultSeed = start;
      clock = Stopwatch()..start();
    });
    var sums = const [0, 0, 0, 0, 0, 0];
    while (done < total && !cancel && mounted) {
      final n = (total - done) < widget.step ? total - done : widget.step;
      final r = live.runLive(j, start + done, n);
      sums = [
        sums[0] + r.village,
        sums[1] + r.mafia,
        sums[2] + r.draws,
        sums[3] + r.announced,
        sums[4] + r.wrongAnnouncements,
        sums[5] + n,
      ];
      if (!mounted) return;
      setState(() {
        done += n;
        result = live.LiveResult(
          j,
          sums[5],
          sums[0],
          sums[1],
          sums[2],
          sums[3],
          sums[4],
        );
      });
      // Let the screen draw between steps (also on the web, one thread).
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    clock?.stop();
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    final saved = savedPerStyle[savedKey(resultJudge ?? judge)]![5];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'بتلعب ماتشات حقيقية جوّه التطبيق بالقاضي اللي تختاره ضد '
                'مافيا ذكية بتتّبع التلميح من غير تخطيط (أسلوب «بوتات J2»، '
                'وده أسهل أسلوب من الـ١٣). العيّنة صغيرة فالرقم بيتغيّر '
                'عن التقرير شوية.',
                style: TextStyle(height: 1.6),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<JudgeId>(
                    key: const Key('live-judge'),
                    value: judge,
                    items: [
                      for (final j in JudgeId.values)
                        DropdownMenuItem(value: j, child: Text(judgeLabel(j))),
                    ],
                    onChanged: running
                        ? null
                        : (v) => setState(() {
                            judge = v ?? judge;
                            result = null;
                            resultJudge = null;
                          }),
                  ),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      key: const Key('live-seed'),
                      controller: seed,
                      enabled: !running,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رقم البداية',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  SegmentedButton<int>(
                    key: const Key('live-count'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 20, label: Text('٢٠')),
                      ButtonSegment(value: 50, label: Text('٥٠')),
                      ButtonSegment(value: 100, label: Text('١٠٠')),
                      ButtonSegment(value: 200, label: Text('٢٠٠')),
                    ],
                    selected: {count},
                    onSelectionChanged: running
                        ? null
                        : (s) => setState(() => count = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: CfButton(
                      running ? 'بيلعب... $done / $count' : 'شغّل $count ماتش',
                      running ? null : run,
                    ),
                  ),
                  if (running) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      key: const Key('live-stop'),
                      onPressed: () => setState(() => cancel = true),
                      child: const Text('وقّف'),
                    ),
                  ],
                ],
              ),
              if (running)
                LinearProgressIndicator(value: done / count, minHeight: 6),
            ],
          ),
        ),
        if (r != null && r.matches > 0) ...[
          const SizedBox(height: 10),
          Panel(
            padding: const EdgeInsets.all(14),
            child: Column(
              key: const Key('live-result'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${judgeLabel(r.judge)} · ${running ? "لسه بيلعب" : "خلص"}',
                  style: titleStyle(size: 24),
                ),
                const SizedBox(height: 6),
                Text(
                  'فازت القرية في ${r.village} من ${r.matches} ماتش: '
                  '${ltr('${pct(r.villagePct)} ± ${r.margin.toStringAsFixed(1)}')}',
                  key: const Key('live-line'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'فازت المافيا ${r.mafia} · تعادل ${r.draws}'
                  '${r.announced > 0 ? " · «مسكتكم» ${r.announced} مرة (غلط: ${r.wrongAnnouncements})" : ""}',
                  style: const TextStyle(color: CfColors.muted),
                ),
                const SizedBox(height: 4),
                Text(
                  'الرقم المحفوظ لنفس القاضي ونفس الأسلوب: '
                  '${ltr('${pct(saved[0])} ± ${saved[1]}')} (${saved[2].toInt()} ماتش). '
                  'بدايات التجربة: من ${resultSeed ?? ''} '
                  'لمدة ${r.matches} ماتش'
                  '${clock == null ? "" : " في ${clock!.elapsed.inSeconds} ثانية"}.',
                  style: const TextStyle(color: CfColors.muted, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// -------------------------------------------------------- tab 3: replay

class ReplayTab extends StatefulWidget {
  const ReplayTab({super.key});

  @override
  State<ReplayTab> createState() => _ReplayTabState();
}

class _ReplayTabState extends State<ReplayTab> {
  final seed = TextEditingController(text: '42');
  var judge = JudgeId.codefather;
  live.Replay? replay;
  var busy = false;

  @override
  void dispose() {
    seed.dispose();
    super.dispose();
  }

  void clear() => setState(() => replay = null);

  Future<void> run() async {
    final start = int.tryParse(seed.text.trim());
    if (start == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب رقم بداية صحيح.')));
      return;
    }
    setState(() => busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final r = live.replay(start, judge);
    if (!mounted) return;
    setState(() {
      replay = r;
      busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = replay;
    final result = switch (r?.match.outcome) {
      Outcome.village => 'فوز القرية',
      Outcome.mafia => 'فوز المافيا',
      Outcome.draw => 'تعادل',
      null => 'اختار القاضي وشغّل ماتش',
    };
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ماتش واحد من أوله لآخره (نفس إعدادات التجربة الحيّة). تحت كل '
                'يوم بيسأل فيه الأهالي القاضي هتشوف شك القاضي في كل لاعب '
                'عايش (قراءة قاضي اللعبة للأحداث العلنية لحد اللحظة دي)، '
                'واللاعب اللي كان مافيا فعلاً مكتوب جنبه «مافيا».',
                style: TextStyle(height: 1.6),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<JudgeId>(
                    key: const Key('judge'),
                    value: judge,
                    items: [
                      for (final j in JudgeId.values)
                        DropdownMenuItem(value: j, child: Text(judgeLabel(j))),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      judge = v;
                      clear();
                    },
                  ),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      key: const Key('replay-seed'),
                      controller: seed,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رقم البداية',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (replay != null) clear();
                      },
                      onSubmitted: (_) => run(),
                    ),
                  ),
                  FilledButton(
                    onPressed: busy ? null : run,
                    child: Text(busy ? 'بيلعب...' : 'شغّل ماتش'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          r == null ? result : '$result · القاضي: ${judgeLabel(r.judge)}',
          key: const Key('result'),
          style: titleStyle(size: 26),
        ),
        if (r != null) ...[
          Text('عدد الجولات: ${r.match.round}'),
          const SizedBox(height: 8),
          if (r.days.isEmpty)
            const Panel(
              child: Text(
                'القاضي ده ما اتسألش في الماتش ده، فمفيش شك يتعرض.',
                style: TextStyle(color: CfColors.muted),
              ),
            ),
          for (final d in r.days) _DayCard(day: d, match: r.match),
          const SizedBox(height: 8),
          Panel(
            child: Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const Key('events'),
                title: const Text('أحداث الماتش'),
                children: [
                  for (final e in r.match.publicEvents)
                    ListTile(
                      dense: true,
                      title: Text(eventLabel(e, (s) => 'لاعب $s')),
                      trailing: Text('جولة ${e.round}'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One day: the judge's suspicion of every living player as a bar.
class _DayCard extends StatelessWidget {
  final live.DaySuspicion day;
  final Match match;
  const _DayCard({required this.day, required this.match});

  @override
  Widget build(BuildContext context) {
    final seats = day.suspicion.keys.toList()
      ..sort((a, b) => day.suspicion[b]!.compareTo(day.suspicion[a]!));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Column(
          key: Key('day-${day.round}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelTitle(
              'اليوم ${day.round}'
              '${day.target == null ? "" : " · القاضي سمّى لاعب ${day.target}"}',
            ),
            for (final s in seats)
              _SuspicionBar(
                seat: s,
                value: day.suspicion[s]!,
                named: s == day.target,
                mafia: match.roles[s] == Role.mafia,
              ),
          ],
        ),
      ),
    );
  }
}

class _SuspicionBar extends StatelessWidget {
  final int seat;
  final double value;
  final bool named, mafia;
  const _SuspicionBar({
    required this.seat,
    required this.value,
    required this.named,
    required this.mafia,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(
          width: 82,
          child: Text(
            'لاعب $seat',
            style: TextStyle(
              fontWeight: named ? FontWeight.w700 : null,
              color: named ? CfColors.softGold : null,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value.clamp(0, 1).toDouble(),
              minHeight: 12,
              backgroundColor: CfColors.card,
              color: mafia ? CfColors.brightRed : CfColors.gold,
            ),
          ),
        ),
        SizedBox(
          width: 58,
          child: Text(
            pct(100 * value),
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 13),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            mafia ? 'مافيا' : '',
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 12,
              color: CfColors.brightRed,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}
