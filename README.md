# ⚽ UEFA EURO 2016 Analysis — SQL (MySQL)

Analysis of the **UEFA EURO 2016 tournament** using a relational database of **18 tables** — 51 matches, 24 teams, 552 players, 108 goals, 201 bookings and 584 substitutions. The project goes beyond basic stats to answer questions a **team analyst, tournament organiser or scout** would ask.

**Tools:** MySQL 8 · multi-table joins (up to 5 tables) · CTEs · window functions (`RANK`, `DENSE_RANK`, `ROW_NUMBER`, `SUM() OVER`) · self-joins · correlated & nested subqueries · conditional aggregation

---

## 🗂️ Database design

![Database ERD](docs/soccer_db_ERD.png)

Core tables: `match_mast` (one row per match) · `match_details` (one row per team per match) · `goal_details` · `player_booked` · `player_in_out` · `penalty_shootout` · `player_mast` · `soccer_team` · `soccer_venue` · `referee_mast`

---

## 🎯 Business problems solved

| # | Question | Who needs it | SQL technique |
|---|---|---|---|
| A1 | Rebuild group standings from raw match results | Data validation | Self-join (team vs opponent) + `RANK() OVER (PARTITION BY group)` |
| A2 | Which stadiums were under-filled? | Organisers, ticketing | Aggregation, capacity utilisation % |
| A3 | When in a match are goals scored? | Coaches, broadcasters | `CASE` bucketing + `% of total` window |
| A4 | Which teams came back after conceding first? | Team analysts | `ROW_NUMBER()` to find each match's first goal, own-goal re-assignment |
| A5 | Which referees are strictest? | Teams, betting/risk | `LEFT JOIN` + `DENSE_RANK()` |
| A6 | Who converts penalties under pressure? | Coaches | Conditional aggregation |
| A7 | Which substitutes made an impact? | Coaches | Three-way join on match + player + substitution |
| A8 | Does squad age relate to how far a team goes? | Scouting, team building | CTE stage mapping + averages |
| A9 | Which clubs supply the most players? | Scouts | Grouping |
| A10 | Top scorer(s) for every team | Media, fans | `RANK() OVER (PARTITION BY team)` |

Plus 14 core tournament questions (host country, top scorers, venue usage, goalless draws, goalkeepers, stoppage time and more).

---

## 💡 Key insights

- **🏆 Antoine Griezmann (France) was top scorer with 6 goals**; Portugal won the final 1–0 through **Eder's 109th-minute goal — scored as a substitute**.
- **18 goals came from substitutes.** Slovakia's Ondrej Duda scored 1 minute after coming on.
- **The 46–60 minute window produced the most goals (19%)**, while 16–30 produced the fewest (7%). Another 8% came in stoppage time.
- **Teams came back after conceding first 13 times** — 6 of those ended in wins (incl. Iceland's famous 2–1 over England and Wales' 3–1 over Belgium).
- **Stadiums were 88–97% full on average.** Marseille's Vélodrome was the fullest (96.5%); Lille's Stade Pierre Mauroy the emptiest (87.7%) — the clearest candidate for pricing changes.
- **Referee strictness varied 4×:** Sergei Karasev averaged 6 cards per match vs 1.5 for Clément Turpin.
- **Penalty shootouts:** Portugal scored 5 of 5 (100%); Italy only 5 of 9 (56%).
- **Squad age made little difference** — average ages ranged only 26.1–27.6 across every stage reached.
- **Juventus and Liverpool supplied the most players (12 each).**
- Rebuilding the group tables from match-level data **matched the official standings**, confirming the data is consistent.

---

## 🔍 Sample queries

<details>
<summary><b>Comebacks — teams that conceded first but didn't lose</b> (window function + own-goal handling)</summary>

```sql
WITH goals_for AS (
    -- an own goal (type 'O') counts for the opponent, so re-assign it
    SELECT g.match_no, g.goal_half, CAST(g.goal_time AS SIGNED) AS minute,
           CASE WHEN g.goal_type = 'O' THEN opp.team_id ELSE g.team_id END AS team_id
    FROM goal_details g
    JOIN match_details opp
      ON g.match_no = opp.match_no AND opp.team_id <> g.team_id
),
ordered_goals AS (
    SELECT match_no, team_id,
           ROW_NUMBER() OVER (PARTITION BY match_no ORDER BY goal_half, minute) AS goal_seq
    FROM goals_for
),
first_goal AS (
    SELECT match_no, team_id AS scored_first FROM ordered_goals WHERE goal_seq = 1
)
SELECT md.match_no, c.country_name AS comeback_team, c2.country_name AS opponent_scored_first,
       CASE md.win_lose WHEN 'W' THEN 'Won' ELSE 'Drew' END AS outcome
FROM first_goal fg
JOIN match_details md  ON fg.match_no = md.match_no AND md.team_id <> fg.scored_first
JOIN soccer_country c  ON md.team_id = c.country_id
JOIN soccer_country c2 ON fg.scored_first = c2.country_id
WHERE md.win_lose IN ('W', 'D');
```
</details>

<details>
<summary><b>Rebuild group standings from match results</b> (self-join + ranking within groups)</summary>

```sql
WITH results AS (
    SELECT t.team_id, t.goal_score AS gf, o.goal_score AS ga,
           CASE t.win_lose WHEN 'W' THEN 3 WHEN 'D' THEN 1 ELSE 0 END AS pts
    FROM match_details t
    JOIN match_details o ON t.match_no = o.match_no AND t.team_id <> o.team_id
    WHERE t.play_stage = 'G'
),
table_calc AS (
    SELECT st.team_group, c.country_name, SUM(r.pts) AS points,
           SUM(r.gf) AS gf, SUM(r.ga) AS ga, SUM(r.gf) - SUM(r.ga) AS gd
    FROM results r
    JOIN soccer_team st   ON r.team_id = st.team_id
    JOIN soccer_country c ON r.team_id = c.country_id
    GROUP BY st.team_group, c.country_name
)
SELECT *, RANK() OVER (PARTITION BY team_group ORDER BY points DESC, gd DESC, gf DESC) AS group_rank
FROM table_calc
ORDER BY team_group, group_rank;
```
</details>

<details>
<summary><b>Stadium utilisation</b></summary>

| venue_name | city | capacity | matches | avg_attendance | avg_fill_pct |
|---|---|---|---|---|---|
| Stade Pierre Mauroy | Lille | 49,822 | 6 | 43,693 | 87.7 |
| Stade Bollaert-Delelis | Lens | 38,223 | 4 | 33,549 | 87.8 |
| … | | | | | |
| Stade de Nice | Nice | 35,624 | 4 | 33,766 | 94.8 |
| Stade Vélodrome | Marseille | 64,354 | 6 | 62,125 | 96.5 |
</details>

All queries are in the [`sql/`](sql) folder.

---

## 📁 Project structure

```
├── docs/
│   └── soccer_db_ERD.png           # database diagram
├── sql/
│   ├── 01_schema.sql               # 18 tables with keys & relationships
│   ├── 02_insert_data.sql          # tournament data
│   ├── 03_tournament_questions.sql # 14 core questions
│   └── 04_advanced_analysis.sql    # 10 advanced business problems
└── README.md
```

## ▶️ How to run

```bash
mysql -u root -p < sql/01_schema.sql
mysql -u root -p < sql/02_insert_data.sql
mysql -u root -p < sql/04_advanced_analysis.sql
```

---

👤 **Ameya Vaidya** — Data Analyst · [LinkedIn](https://www.linkedin.com/in/vaidya-ameya) · [GitHub](https://github.com/Ameya-DA17)
