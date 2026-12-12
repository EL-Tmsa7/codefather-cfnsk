"""Goal G6: writes the two final-number CSV files for the report.

  python -I results/final/make_final_csv.py

1. experiments_7_judges_13_styles.csv - the seven judges of the experiments
   screen over the 13 Mafia styles of the gym, on the unseen set F5 (Goal J5
   and G5). Read from results/j5/final_F5*.csv; nothing is re-computed.
2. all_stages_summary.csv - one row per judge and stage, from the Task 1
   delivery to the final judges, with the start set each number was measured on.
"""
import csv, pathlib

here = pathlib.Path(__file__).parent
j5 = here.parent / 'j5'

# ---- file 1 -------------------------------------------------------------
sources = [
    ('final_F5.csv', ['blind', 'scout_J4', 'scout_J5', 'informant_J4',
                      'informant_J5', 'codefather_J4']),
    ('final_F5_tuned.csv', ['codefather_J5', 'codefather_J5_hints']),
    ('final_F5_task1.csv', ['rookie', 'mentor', 'boss']),
]
# informant_J5 and codefather_J5 of final_F5.csv (untuned mix) are replaced:
# only the tuned Codefather J5 is the one the app uses (TEST_REPORT J5-6b).
skip = {('final_F5.csv', 'codefather_J5'), ('final_F5.csv', 'codefather_J5_hints')}
rows = []
for name, judges in sources:
    with open(j5 / name, newline='', encoding='utf-8') as f:
        for r in csv.DictReader(f):
            j = r['judge']
            if not j or j not in judges or r['style'].startswith('#'):
                continue
            rows.append({
                'judge': j, 'mafia_style': r['style'],
                'hidden_from_tuning': r['hidden'],
                'matches': r['matches'], 'village_win_pct': r['village_pct'],
                'margin95_points': r['margin95'], 'hints_right_pct': r['hint_pct'],
                'gotcha_pct_of_matches': r['gotcha_pct'],
                'wrong_gotcha_matches': r['wrong_matches'],
            })
with open(here / 'experiments_7_judges_13_styles.csv', 'w', newline='',
          encoding='utf-8') as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0]))
    w.writeheader(); w.writerows(rows)

# ---- file 2 -------------------------------------------------------------
H = ['stage', 'judge', 'mafia', 'start_set', 'matches', 'village_win_pct',
     'note', 'source']
S = []
def add(*a): S.append(dict(zip(H, a)))
t1 = 'Task 1 delivery b2dc1ee, TEST_REPORT section 21/25'
for j, v in [('Dumb baseline', 19.03), ('Easy', 51.43), ('Medium', 72.71), ('Hard', 95.97)]:
    add('Task 1', j, 'random Mafia, Task 1 rules', '50,000 shared starts', 50000, v, 'judge accuracy in report: 29.95 / 70.95 / 73.58 / 90.22', t1)
for j, v in [('Easy', 50.93), ('Medium', 72.37), ('Hard', 96.47)]:
    add('Task 1 sensitivity, before', j, 'random Mafia', 'seed 42, 3,000 starts', 3000, v, '', 'TEST_REPORT reviewer trial')
for j, v in [('Easy', 48.33), ('Medium', 65.83), ('Hard', 79.03)]:
    add('Task 1 sensitivity, after', j, 'Mafia follow the advice unless named (S100)', 'seed 42, 3,000 starts', 3000, v, 'judge not changed or tuned', 'T2-RUN-01 reproduction')
add('Task 2 P02-01', 'Hard (Task 1 settings)', 'smart Mafia S100', 'B, 50,000', 50000, 78.45, '', 'T2-RUN-01 final test')
add('Task 2 P02-01', 'Hard (tuned, threshold 74%)', 'smart Mafia S100', 'B, 50,000', 50000, 80.82, '79.22 with the 95% threshold', 'T2-RUN-01 final test')
for j, v in [('New Easy', 55.01), ('New Medium', 69.65), ('New Hard', 80.55)]:
    add('Task 2 P02-01b', j, 'smart Mafia S100', 'D, 50,000', 50000, v, 'new Hard 78.88 with the 95% threshold', 'T2-RUN-02')
add('J1', 'Codefather J1', 'smart Mafia', 'unseen, 50,000', 50000, 87.88, 'announcements 98.9% right', 'J1-RUN-01')
for j, v in [('Blind', 68.93), ('Informant J2', 85.02), ('Codefather J2', 96.43)]:
    add('J2', j, 'smart Mafia (J2 bots)', 'unseen, 50,000', 50000, v, 'Easy about 75', 'J2-RUN-01')
for j, v in [('Blind', 13.88), ('Scout', 10.62), ('Informant', 11.30), ('Codefather J3', 35.22)]:
    add('J3', j, 'cunning Mafia, doubting village', 'F3, 50,000', 50000, v, '', 'J3-RUN-01')
for j, v in [('Blind', 13.90), ('Scout J4', 23.37), ('Informant J4', 33.84), ('Codefather J4', 67.83)]:
    add('J4', j, 'cunning Mafia (one style)', 'F4, 50,000', 50000, v, 'no innocent accused by Gotcha', 'J4-RUN-01')
avg = {}
for r in rows:
    pass
import collections
acc = collections.defaultdict(list)
for r in rows:
    acc[r['judge']].append(float(r['village_win_pct']))
for j in ['blind', 'rookie', 'mentor', 'boss', 'scout_J4', 'scout_J5',
          'informant_J4', 'informant_J5', 'codefather_J4', 'codefather_J5']:
    v = acc[j]
    add('J5 / G5 final', j, 'average over 13 Mafia styles', 'F5', 'see experiments csv', round(sum(v) / len(v), 2), 'plain mean of the 13 style rows', 'J5-RUN-01, J5-6b, G5-RUN-01')
add('J5 app row', 'Codefather J5', "app's rotating bots", 'F5, 50,000', 50000, 66.32, '0 wrong Gotcha; margin 0.41', 'J5-6b')
add('J5 app row', 'Codefather J4', "app's rotating bots", 'F5, 50,000', 50000, 60.96, '493 matches with a wrong Gotcha', 'J5-6')
add('J5 app row', 'Informant J5', "app's rotating bots", 'F5, 50,000', 50000, 54.15, '', 'J5-6')
with open(here / 'all_stages_summary.csv', 'w', newline='', encoding='utf-8') as f:
    w = csv.DictWriter(f, fieldnames=H)
    w.writeheader(); w.writerows(S)
print(len(rows), 'rows in file 1;', len(S), 'rows in file 2')
for j in ['blind','rookie','mentor','boss','scout_J4','scout_J5','informant_J4','informant_J5','codefather_J4','codefather_J5']:
    print(j, round(sum(acc[j])/len(acc[j]),2))
