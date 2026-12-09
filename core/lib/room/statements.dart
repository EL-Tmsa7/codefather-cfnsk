/// The closed sentence list of the room (A06, د-5, FU-04) and how each
/// sentence is written in Arabic. Wording is gender-neutral because the
/// characters can be women (as in the narrator lines and the event labels).
library;

enum StatementKind {
  /// "I suspect X" (event ACCUSE). Can carry a reason against X.
  suspect,

  /// "I am innocent" (CLAIM_INNOCENT). Can carry a reason in the speaker's
  /// favour; this is how an accused player replies.
  innocent,

  /// "I am the Detective" (CLAIM_ROLE DETECTIVE).
  claimDetective,

  /// "I checked X: Mafia" (CLAIM_CHECK, result MAFIA).
  checkedMafia,

  /// "I checked X: not Mafia" (CLAIM_CHECK, result NOT_MAFIA).
  checkedNotMafia,

  /// "I trust X" (TRUST).
  trust,

  /// A challenge to one recent public statement (CHALLENGE). The target is
  /// that statement's speaker.
  challenge,

  /// "I will vote for X" (WILL_VOTE).
  willVote,

  /// "Why did you vote for ...?" asked to X (ASK_WHY_VOTE).
  askWhyVote,

  /// "I am the Doctor and I protected X" (CLAIM_PROTECT).
  claimProtect,

  /// Nothing to say (PASS).
  pass;

  bool get needsTarget => switch (this) {
    innocent || claimDetective || pass => false,
    _ => true,
  };

  /// The button text in the compose sheet.
  String get label => switch (this) {
    suspect => 'شكّي في…',
    innocent => 'أنا مش مافيا',
    claimDetective => 'دوري المحقق',
    checkedMafia => 'كشفت على…: مافيا',
    checkedNotMafia => 'كشفت على…: مش مافيا',
    trust => 'عندي ثقة في…',
    challenge => 'بعترض على كلام…',
    willVote => 'هصوّت ضد…',
    askWhyVote => 'ليه صوتك راح كدا؟',
    claimProtect => 'دوري الدكتور وحميت…',
    pass => 'معنديش كلام',
  };
}

/// One sentence said in the discussion, as the players see it.
class Statement {
  final int speaker;
  final StatementKind kind;
  final int? target;

  /// The ready-made reason, if one was picked.
  final String? reason;

  /// For [StatementKind.challenge]: the text of the challenged sentence.
  final String? quoted;

  /// For [StatementKind.askWhyVote]: the asked player's latest vote
  /// (null = abstained); filled by the match.
  final int? votedFor;

  const Statement(
    this.speaker,
    this.kind, {
    this.target,
    this.reason,
    this.quoted,
    this.votedFor,
  });

  Statement withVote(int? vote) => Statement(
    speaker,
    kind,
    target: target,
    reason: reason,
    quoted: quoted,
    votedFor: vote,
  );

  /// The sentence without reason or catchphrase.
  String sentence(String Function(int seat) name) {
    final x = target == null ? '' : name(target!);
    return switch (kind) {
      StatementKind.suspect => 'شكّي في $x',
      StatementKind.innocent => 'أنا مش مافيا',
      StatementKind.claimDetective => 'أنا دوري المحقق',
      StatementKind.checkedMafia => 'كشفت على $x: مافيا',
      StatementKind.checkedNotMafia => 'كشفت على $x: مش مافيا',
      StatementKind.trust => 'عندي ثقة في $x',
      StatementKind.challenge =>
        quoted == null ? 'بعترض على كلام $x' : 'بعترض على كلام $x: «$quoted»',
      StatementKind.willVote => 'هصوّت ضد $x',
      StatementKind.askWhyVote =>
        votedFor == null
            ? 'يا $x، ليه امتنعت عن التصويت؟'
            : 'يا $x، ليه صوتك راح ضد ${name(votedFor!)}؟',
      StatementKind.claimProtect => 'أنا دوري الدكتور، وحميت $x',
      StatementKind.pass => 'معنديش كلام دلوقتي',
    };
  }

  /// Sentence plus reason, as previewed before sending (A06).
  String text(String Function(int seat) name) {
    final s = sentence(name);
    return reason == null ? s : '$s. والسبب: $reason';
  }
}
