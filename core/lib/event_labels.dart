/// Readable Arabic labels for the event log and the export (review item 15).
/// [name] turns a seat into the character name shown in the match.
library;

import 'judge.dart' show Event;

const _roles = {
  'MAFIA': 'مافيا',
  'DOCTOR': 'دكتور',
  'DETECTIVE': 'محقق',
  'CITIZEN': 'مواطن',
};

String roleLabel(String? role) => _roles[role] ?? (role ?? '');

String eventLabel(Event e, String Function(int seat) name) {
  final a = e.actor == null ? '' : name(e.actor!);
  final t = e.target == null ? '' : name(e.target!);
  return switch (e.type) {
    'DEAL' => 'دور $t: ${roleLabel(e.result)}',
    'NIGHT_START' => 'الليل بدأ',
    'DAY_START' => 'الصبح طلع',
    'MAFIA_WARNING' => 'تحذير للمافيا: ليلتين من غير هدف',
    'MAFIA_KILL_CHOICE' =>
      e.target == null ? 'اختيار $a: بدون قتل' : 'اختيار $a: قتل $t',
    'DOCTOR_PROTECT' =>
      e.target == null ? 'الدكتور مختارش حد' : 'الدكتور حمى $t',
    'DETECTIVE_CHECK' => 'المحقق كشف على $t',
    'DETECTIVE_RESULT' =>
      e.result == 'MAFIA' ? 'النتيجة: $t مافيا' : 'النتيجة: $t مش مافيا',
    'DEATH_ANNOUNCE' => 'وفاة بالليل: $t',
    'NO_DEATH_ANNOUNCE' => 'محدش مات الليلة دي',
    'ACCUSE' => e.target == null ? 'كلام من $a' : 'شك من $a في $t',
    'TRUST' => 'ثقة من $a في $t',
    'CHALLENGE' => 'اعتراض من $a على كلام $t',
    'WILL_VOTE' => '$a هيصوّت ضد $t',
    'ASK_WHY_VOTE' => 'سؤال من $a لـ $t عن صوته',
    'CLAIM_PROTECT' => 'ادعاء من $a: «أنا الدكتور وحميت $t»',
    'PASS' => '$a معندوش كلام',
    'PRISON_VOTE' =>
      e.result == 'YES' ? '$a موافق على سجن $t' : '$a مش موافق على سجن $t',
    'CLAIM_ROLE' => 'ادعاء من $a: «أنا ${roleLabel(e.claimedRole)}»',
    'CLAIM_INNOCENT' => 'إعلان براءة من $a',
    'CLAIM_CHECK' =>
      e.result == 'MAFIA'
          ? 'ادعاء كشف من $a: $t مافيا'
          : 'ادعاء كشف من $a: $t مش مافيا',
    'ASK_CODEFATHER' =>
      e.actor == null
          ? 'شك القاضي: $t'
          : 'سؤال من $a للقاضي، وشك القاضي: $t${e.result == null ? '' : ' (${e.result})'}',
    'CODEFATHER_ANNOUNCE' => 'القاضي: مسكتكم!',
    'VOTE' => e.target == null ? 'امتناع عن التصويت: $a' : 'صوت $a ضد $t',
    'ELIMINATE' => 'طرد من القرية: $t',
    'VOTE_TIE' => 'تعادل في التصويت، محدش اتطرد',
    'NO_VOTES' => 'الكل امتنع، محدش اتطرد',
    'ROLE_REVEAL' => 'دور $t: ${roleLabel(e.result)}',
    'PRISON_BALLOT' => 'تصويت السجن',
    'JAIL' => 'سجن: $t',
    'NO_JAIL' => 'محدش اتسجن',
    'GAME_END' => switch (e.note) {
      'LAST_MAFIA_OUT' => 'القرية كسبت: آخر مافيا خرج',
      'PARITY' => 'المافيا كسبت',
      'THREE_TARGETLESS_NIGHTS' =>
        'القرية كسبت: المافيا قعدت 3 ليالي من غير هدف',
      'FIFTEEN_INACTIVE_ROUNDS' => 'تعادل: 15 جولة من غير ما حد يخرج',
      _ => 'الماتش خلص',
    },
    _ => e.type,
  };
}
