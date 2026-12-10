/// The Task 2 judges (P02-01b): new Easy and new Medium, tuned only against
/// the smart Mafia. The Task 1 judges in easy.dart and medium.dart stay
/// frozen. The new Hard judge is the Task 1 Bayesian model with new
/// [HardParams] (see task2.dart).
library;

import 'hard_opening.dart' show guidedDays, teamPairs;
import 'judge.dart' show Event;
import 'reverse_plan.dart' show TeamModel;

/// What the public log proves, shared by both new judges.
class PublicFacts {
  final List<Event> claims = []; // CLAIM_CHECK ... MAFIA
  final Set<int> knownInnocent = {}; // night victims and revealed innocents
  final Set<int> knownMafia = {}; // revealed Mafia (room rules)
  final Set<int> nightVictims = {};
  final List<Event> votes = [];

  PublicFacts(Iterable<Event> events) {
    for (final e in events) {
      if (e.visibility != 'ALL') continue;
      if (e.type == 'DEATH_ANNOUNCE' && e.target != null) {
        nightVictims.add(e.target!);
        knownInnocent.add(e.target!);
      }
      if (e.type == 'ROLE_REVEAL' && e.target != null) {
        (e.result == 'MAFIA' ? knownMafia : knownInnocent).add(e.target!);
      }
      if (e.actor == null || e.target == null) continue;
      if (e.type == 'VOTE') votes.add(e);
      if (e.type == 'CLAIM_CHECK' && e.result == 'MAFIA') claims.add(e);
    }
  }
}

/// New Easy judge: public rule points only, no list of possible teams.
/// Weights (tuned by Hill Climbing against the smart Mafia):
///  0 each Mafia claim a player makes
///  1 extra per claim when two or more players claim
///  2 claimant whose named player is proven innocent (proven liar)
///  3 named by a claimant who is proven innocent (a true Detective)
///  4 named by any claim
///  5 claimant whose named player is proven Mafia (a true Detective)
///  6 named by a proven liar
///  7 voted for a player later killed at night
///  8 (J4, optional) per living player with whom no accusation or free-day
///    vote was exchanged in either direction (the cunning Mafia never name
///    a teammate, so teammates stay silent about each other)
///  9 (J4, optional) per distinct player who accused or voted for him on a
///    free day (a Mafia member is never named by its two teammates)
/// 10 (J5, optional; the room rules reveal the roles of the expelled and
///    jailed) per accusation or free-day vote by a revealed Mafia member
///    naming him
/// 11 (J5, optional) per accusation or free-day vote of his naming a
///    revealed Mafia member
/// 12 (J5, optional) per free day on which he voted for the same player as
///    a revealed Mafia member
class Easy2Judge {
  final List<double> w;
  const Easy2Judge(this.w);

  static const names = [
    'claim',
    'competingClaims',
    'provenLiar',
    'namedByTrueDetective',
    'named',
    'trueDetective',
    'namedByLiar',
    'votedForVictim',
  ];

  /// All weights with the optional J4 and J5 rules.
  static const allNames = [
    ...names,
    'mutualSilence',
    'namers',
    'namedByRevealedMafia',
    'namedRevealedMafia',
    'coVoteRevealedMafia',
  ];
  static const defaults = [4.0, 4.0, 8.0, 8.0, 0.0, 0.0, 0.0, 1.0];

  Map<int, double> points(Iterable<Event> events, List<int> seats) {
    final f = PublicFacts(events);
    final p = {for (final s in seats) s: 0.0};
    void add(int? id, double d) {
      if (id != null && p.containsKey(id)) p[id] = p[id]! + d;
    }

    final claimants = f.claims.map((c) => c.actor!).toSet();
    for (final c in f.claims) {
      add(c.actor, w[0]);
      if (claimants.length > 1) add(c.actor, w[1]);
      add(c.target, w[4]);
      if (f.knownInnocent.contains(c.target)) {
        add(c.actor, w[2]);
      }
      if (f.knownInnocent.contains(c.actor)) add(c.target, w[3]);
      if (f.knownMafia.contains(c.target)) add(c.actor, w[5]);
    }
    for (final c in f.claims) {
      if (f.knownInnocent.contains(c.target)) continue;
      final liar = f.claims.any(
        (o) => o.actor == c.actor && f.knownInnocent.contains(o.target),
      );
      if (liar) add(c.target, w[6]);
    }
    for (final v in f.votes) {
      if (f.nightVictims.contains(v.target)) add(v.actor, w[7]);
    }
    if (w.length > 8) {
      final named = <(int, int)>{};
      final namers = <int, Set<int>>{};
      for (final (a, t) in teamPairs(events)) {
        named.add((a, t));
        (namers[t] ??= {}).add(a);
      }
      final living = seats
          .where((s) => !f.nightVictims.contains(s))
          .toList();
      for (final s in seats) {
        final silent = living.where(
          (q) => q != s && !named.contains((s, q)) && !named.contains((q, s)),
        );
        add(s, w[8] * silent.length + w[9] * (namers[s]?.length ?? 0));
      }
    }
    if (w.length > 10 && f.knownMafia.isNotEmpty) {
      for (final (a, t) in teamPairs(events)) {
        if (f.knownMafia.contains(a)) add(t, w[10]);
        if (f.knownMafia.contains(t)) add(a, w[11]);
      }
      if (w.length > 12 && w[12] != 0) {
        final guided = guidedDays(events.where((e) => e.visibility == 'ALL'));
        final byRound = <int, Map<int, int>>{};
        for (final v in f.votes) {
          if (guided.contains(v.round)) continue;
          (byRound[v.round] ??= {})[v.actor!] = v.target!;
        }
        for (final day in byRound.values) {
          for (final m in f.knownMafia) {
            final t = day[m];
            if (t == null) continue;
            day.forEach((voter, target) {
              if (voter != m && target == t) add(voter, w[12]);
            });
          }
        }
      }
    }
    return p;
  }

  int recommend(Iterable<Event> events, List<int> order) {
    final p = points(events, order);
    return order.reduce((a, b) => p[b]! > p[a]! ? b : a);
  }
}

/// New Medium judge: constraint satisfaction. It keeps only the Mafia teams
/// the rules allow (from MediumJudge.feasible), scores each one, and names
/// the best team's most suspicious member. Weights:
///  0 a claim by a non-member that names a member (consistent Detective)
///  1 a claim by a non-member that names a non-member (inconsistent)
///  2 a claim by a member that names a member (Mafia rarely do this)
///  3 a claim by a member that names a non-member (Mafia cover story)
///  4 per non-member claimant (several Detectives are unlikely)
///  5 weight of public ordinary votes (the Hard model's vote log-ratios)
///  6 weight of the new Easy points of the members
///  7 (J2, optional) per accusation or free-day vote between two members of
///    the team; the smarter bots' Mafia never do it (pairs from teamPairs)
///  8 (J4, optional) per pair of members who never named each other
///  9 (J4, optional) per night whose victim was the team's best kill by
///    the cunning Mafia's playbook (needs a [ReversePlanner])
/// 10 (J4, optional) per member accusation a Mafia member of this team
///    could make (one of its three top innocents)
/// 11 (J4, optional) per member accusation it could not make
/// 12 (J4, optional) how well the team explains its members' accusations,
///    claims and votes under the playbook (log-likelihood ratio, the day
///    part of Codefather J4's model; needs a [ReversePlanner])
class Medium2Judge {
  final List<double> w;
  final Easy2Judge easy;
  const Medium2Judge(this.w, this.easy);

  static const names = [
    'consistentDetective',
    'inconsistentDetective',
    'mafiaNamesMafia',
    'mafiaNamesInnocent',
    'perDetective',
    'ordinaryVotes',
    'easyPoints',
    'teammatePair',
    'silentPair',
    'nightBest',
    'accusationFits',
    'accusationMisfits',
    'playbookDay',
  ];
  static const defaults = [1.0, -2.0, -2.0, 1.0, -8.0, 0.0, 1.0];

  Map<int, double> scores(
    List<Event> events,
    List<int> order,
    List<List<int>> feasibleTeams,
    List<double> ordinaryWeights, {
    Iterable<(int, int)> pairs = const [],
    TeamModel? planner,
  }) {
    final f = PublicFacts(events);
    final j4 = w.length > 8;
    final named = <(int, int)>{
      if (j4)
        for (final (a, t) in teamPairs(events)) (a, t),
    };
    if (j4 && planner != null) planner.load(events);
    final pairWeight = w.length > 7 ? w[7] : 0.0;
    final pairList = pairWeight == 0 ? const <(int, int)>[] : [...pairs];
    final all = [for (var i = 1; i <= 15; i++) i];
    final pts = easy.points(events, all);
    var best = double.negativeInfinity;
    List<int>? bestTeam;
    for (final team in feasibleTeams) {
      var s = 0.0;
      final detectives = <int>{};
      for (final c in f.claims) {
        final named = team.contains(c.target);
        if (team.contains(c.actor)) {
          s += named ? w[2] : w[3];
        } else {
          detectives.add(c.actor!);
          s += named ? w[0] : w[1];
        }
      }
      s += w[4] * detectives.length;
      for (final (a, t) in pairList) {
        if (team.contains(a) && team.contains(t)) s += pairWeight;
      }
      for (final id in team) {
        s += w[5] * ordinaryWeights[id] + w[6] * pts[id]!;
      }
      if (j4) {
        for (var i = 0; i < team.length; i++) {
          for (var k = i + 1; k < team.length; k++) {
            final a = team[i], b = team[k];
            if (!named.contains((a, b)) && !named.contains((b, a))) s += w[8];
          }
        }
        if (planner != null) {
          final (best, fit, misfit) = planner.fitCounts(team);
          s += w[9] * best + w[10] * fit + w[11] * misfit;
          if (w.length > 12 && w[12] != 0) s += w[12] * planner.dayScore(team);
        }
      }
      if (s > best) {
        best = s;
        bestTeam = team;
      }
    }
    if (bestTeam == null) throw StateError('No feasible Mafia team');
    // The best team's members first, then the Easy points break ties.
    return {
      for (final id in order)
        id: (bestTeam.contains(id) ? 1e6 : 0) + pts[id]! + ordinaryWeights[id],
    };
  }

  int recommend(
    List<Event> events,
    List<int> order,
    List<List<int>> feasibleTeams,
    List<double> ordinaryWeights, {
    Iterable<(int, int)> pairs = const [],
    TeamModel? planner,
  }) {
    final s = scores(
      events,
      order,
      feasibleTeams,
      ordinaryWeights,
      pairs: pairs,
      planner: planner,
    );
    return order.reduce((a, b) => s[b]! > s[a]! ? b : a);
  }
}
