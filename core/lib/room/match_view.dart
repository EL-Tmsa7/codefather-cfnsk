/// What a match screen reads and does (Goal G4).
///
/// The one-phone match ([RoomMatch]) and an online player's copy
/// ([RemoteMatch], built from what the host's phone sends to that player)
/// both implement it, so the same screens show both. Nothing here reveals a
/// hidden role: an online copy only knows its own role, its Mafia teammates
/// and the roles already revealed.
library;

import '../judge.dart' show Event;
import '../match.dart' show Role;
import 'facts.dart';
import 'room_match.dart';
import 'statements.dart';

abstract interface class MatchView {
  RoomSettings get settings;
  Map<int, SeatInfo> get seats;
  RoomPhase get phase;
  int get round;
  bool get ended;
  Set<int> get alive;
  List<int> get living;
  List<int> get livingHumans;

  /// Every seat, 1 to 15.
  List<int> get allSeats;
  List<FeedEntry> get feed;
  int get phaseFeed;

  /// The public events (visibility ALL), in order.
  List<Event> get publicLog;
  PrivateTurn? get currentTurn;
  bool get turnStarted;
  bool get holding;

  /// Online: the shared night is running, and its time left.
  bool get nightOpen;
  double get nightLeft;
  List<int> get doneTurns;
  double get turnLeft;
  double get discussionLeft;
  bool get botsDone;
  bool get askedToday;
  bool get hintAvailable;
  bool get canAsk;
  int? get hintTarget;
  Verdict? get verdict;
  List<int> get accused;
  Map<int, String?> get gotchaReasons;
  MatchSummary? get summary;

  /// The Doctor's protection of last night (seen by the Doctor only).
  int? get previousProtection;

  /// Nights in a row without a target (seen by the Mafia only).
  int get targetless;
  Role roleOf(int seat);
  String name(int seat);

  /// Who died in the night that just ended (null when nobody died).
  int? get nightVictim;

  /// The event that ended the match (only once [ended]).
  Event get endEvent;

  // The current player's private view.
  bool? get detectiveSawMafia;
  List<int> nightOptions(int seat);
  Map<int, int> mafiaTeamPicks();
  List<int> mafiaTeammates(int seat);
  bool botsAgreeWith(int pick);

  // Built from public information only.
  int? lastVoteOf(int seat);
  List<int> askWhyTargets(int speaker);
  List<FeedEntry> challengeable(int speaker);
  List<Fact> reasonsFor(StatementKind kind, int speaker, int? target);

  /// Online discussion: the wait before [seat]'s next sentence, and
  /// whether he may answer an accusation at once.
  double talkWait(int seat);
  bool owesReply(int seat);

  /// Ready to vote: players and bots ready, out of the living; whether this
  /// phone pressed; press or take back.
  int get readyCount;
  int get readyTotal;
  bool get readyPressed;
  void toggleReady();

  // Actions.
  void startTurn();
  void endTurn();
  void confirmNight(int? target);
  void castVote(int? target);
  void castPrison(Map<int, bool> approve);
  void speak(Statement s);
  void askJudge(int requester);
  void endDiscussion();
  void continueGame();
  void tick(double seconds);
}

// ------------------------------------------------- shared public helpers

int? lastVoteIn(Iterable<Event> public, int seat) {
  final v = public.where((e) => e.type == 'VOTE' && e.actor == seat);
  return v.isEmpty ? null : v.last.target;
}

List<int> askWhyTargetsIn(Iterable<Event> public, List<int> living, int me) => [
  for (final s in living)
    if (s != me && public.any((e) => e.type == 'VOTE' && e.actor == s)) s,
];

List<FeedEntry> challengeableIn(List<FeedEntry> feed, int round, int me) => [
  for (final f in feed.reversed)
    if (f.round == round &&
        f.kind == FeedKind.statement &&
        f.speaker != me &&
        f.statement?.kind != StatementKind.challenge)
      f,
].take(6).toList();

/// Ready-made reasons for a sentence (FU-04): against the target of an
/// accusation or challenge, in favour of the speaker for "I am innocent"
/// and of the target for "I trust X". [events] may hold hidden events:
/// [factsAbout] reads the public ones only.
List<Fact> reasonsIn(
  Iterable<Event> events,
  String Function(int seat) name,
  StatementKind kind,
  int speaker,
  int? target,
) => switch (kind) {
  StatementKind.suspect ||
  StatementKind.willVote ||
  StatementKind.challenge ||
  StatementKind.askWhyVote when target != null => factsAbout(
    events,
    target,
    name,
    against: true,
  ),
  StatementKind.innocent => factsAbout(events, speaker, name, against: false),
  StatementKind.trust when target != null => factsAbout(
    events,
    target,
    name,
    against: false,
  ),
  _ => const [],
};

int? nightVictimIn(Iterable<Event> public) {
  final death = public.lastWhere(
    (e) => e.type == 'DEATH_ANNOUNCE' || e.type == 'NO_DEATH_ANNOUNCE',
  );
  return death.type == 'DEATH_ANNOUNCE' ? death.target : null;
}
