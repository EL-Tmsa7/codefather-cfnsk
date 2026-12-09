/// The Task 2 judges (P02-01b): new Easy and new Medium, tuned only against
/// the smart Mafia. The Task 1 judges in easy.dart and medium.dart stay
/// frozen. The new Hard judge is the Task 1 Bayesian model with new
/// [HardParams] (see task2.dart).
library;

import 'judge.dart' show Event;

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
  ];
  static const defaults = [1.0, -2.0, -2.0, 1.0, -8.0, 0.0, 1.0];

  Map<int, double> scores(
    List<Event> events,
    List<int> order,
    List<List<int>> feasibleTeams,
    List<double> ordinaryWeights, {
    Iterable<(int, int)> pairs = const [],
  }) {
    final f = PublicFacts(events);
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
  }) {
    final s = scores(
      events,
      order,
      feasibleTeams,
      ordinaryWeights,
      pairs: pairs,
    );
    return order.reduce((a, b) => s[b]! > s[a]! ? b : a);
  }
}
