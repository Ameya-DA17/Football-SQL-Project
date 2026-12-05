-- ============================================================
-- 04. Advanced analysis — performance, operations & scouting insights
--     CTEs, window functions, self-joins, conditional aggregation
-- ============================================================
USE soccer_db;

-- ------------------------------------------------------------
-- A1. Rebuild the group tables from raw match results
-- Problem: validate the official standings table against match-level data
-- ------------------------------------------------------------
WITH results AS (
    SELECT t.team_id,
           t.goal_score AS gf,
           o.goal_score AS ga,
           CASE t.win_lose WHEN 'W' THEN 3 WHEN 'D' THEN 1 ELSE 0 END AS pts
    FROM match_details t
    JOIN match_details o
      ON t.match_no = o.match_no AND t.team_id <> o.team_id      -- opponent row
    WHERE t.play_stage = 'G'
),
table_calc AS (
    SELECT st.team_group, c.country_name,
           COUNT(*) AS played, SUM(r.pts) AS points,
           SUM(r.gf) AS gf, SUM(r.ga) AS ga, SUM(r.gf) - SUM(r.ga) AS gd
    FROM results r
    JOIN soccer_team st   ON r.team_id = st.team_id
    JOIN soccer_country c ON r.team_id = c.country_id
    GROUP BY st.team_group, c.country_name
)
SELECT team_group, country_name, played, points, gf, ga, gd,
       RANK() OVER (PARTITION BY team_group
                    ORDER BY points DESC, gd DESC, gf DESC) AS group_rank
FROM table_calc
ORDER BY team_group, group_rank;

-- ------------------------------------------------------------
-- A2. Stadium utilisation (attendance vs capacity)
-- Problem: which venues were under-filled — useful for ticket pricing & allocation
-- ------------------------------------------------------------
SELECT v.venue_name, ci.city, v.aud_capacity,
       COUNT(*)                                        AS matches,
       ROUND(AVG(m.audience))                          AS avg_attendance,
       ROUND(100 * AVG(m.audience) / v.aud_capacity, 1) AS avg_fill_pct
FROM match_mast m
JOIN soccer_venue v ON m.venue_id = v.venue_id
JOIN soccer_city ci ON v.city_id = ci.city_id
GROUP BY v.venue_name, ci.city, v.aud_capacity
ORDER BY avg_fill_pct;

-- ------------------------------------------------------------
-- A3. When are goals scored? (15-minute buckets)
-- Problem: identify high-risk periods for coaching & broadcast ad slots
-- ------------------------------------------------------------
WITH goals AS (
    SELECT CAST(goal_time AS UNSIGNED) AS minute, goal_schedule
    FROM goal_details
),
bucketed AS (
    SELECT CASE
             WHEN goal_schedule = 'ET' OR minute > 90 AND goal_schedule <> 'ST' THEN '91-120 (extra time)'
             WHEN goal_schedule = 'ST' THEN '45+/90+ (stoppage)'
             WHEN minute <= 15 THEN '01-15'
             WHEN minute <= 30 THEN '16-30'
             WHEN minute <= 45 THEN '31-45'
             WHEN minute <= 60 THEN '46-60'
             WHEN minute <= 75 THEN '61-75'
             ELSE '76-90' END AS period
    FROM goals
)
SELECT period,
       COUNT(*)                                          AS goals,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_goals
FROM bucketed
GROUP BY period
ORDER BY period;

-- ------------------------------------------------------------
-- A4. Comebacks — teams that conceded first but did not lose
-- Problem: measure resilience; ROW_NUMBER finds each match's first goal
-- ------------------------------------------------------------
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
    SELECT match_no, team_id AS scored_first
    FROM ordered_goals
    WHERE goal_seq = 1
)
SELECT md.match_no,
       c.country_name           AS comeback_team,
       c2.country_name          AS opponent_scored_first,
       CASE md.win_lose WHEN 'W' THEN 'Won' ELSE 'Drew' END AS outcome,
       m.goal_score             AS final_score,
       m.decided_by
FROM first_goal fg
JOIN match_details md ON fg.match_no = md.match_no
                     AND md.team_id <> fg.scored_first
JOIN match_mast m        ON md.match_no = m.match_no
JOIN soccer_country c    ON md.team_id = c.country_id
JOIN soccer_country c2   ON fg.scored_first = c2.country_id
WHERE md.win_lose IN ('W', 'D')
ORDER BY md.match_no;

-- ------------------------------------------------------------
-- A5. Referee discipline profile
-- Problem: which referees are strictest? (cards per match, ranked)
-- ------------------------------------------------------------
WITH ref_cards AS (
    SELECT m.referee_id,
           COUNT(DISTINCT m.match_no) AS matches,
           COUNT(pb.player_id)        AS cards
    FROM match_mast m
    LEFT JOIN player_booked pb ON m.match_no = pb.match_no
    GROUP BY m.referee_id
)
SELECT r.referee_name, rc.matches, rc.cards,
       ROUND(rc.cards / rc.matches, 2)                               AS cards_per_match,
       DENSE_RANK() OVER (ORDER BY rc.cards / rc.matches DESC)        AS strictness_rank
FROM ref_cards rc
JOIN referee_mast r ON rc.referee_id = r.referee_id
ORDER BY strictness_rank;

-- ------------------------------------------------------------
-- A6. Penalty shootout conversion by team
-- Problem: who is reliable under pressure?
-- ------------------------------------------------------------
SELECT c.country_name,
       COUNT(*)                                                    AS penalties_taken,
       SUM(CASE WHEN ps.score_goal = 'Y' THEN 1 ELSE 0 END)        AS scored,
       ROUND(100 * AVG(CASE WHEN ps.score_goal = 'Y' THEN 1 ELSE 0 END), 1) AS conversion_pct
FROM penalty_shootout ps
JOIN soccer_country c ON ps.team_id = c.country_id
GROUP BY c.country_name
ORDER BY conversion_pct DESC, penalties_taken DESC;

-- ------------------------------------------------------------
-- A7. Impact substitutes — goals scored by players who came off the bench
-- Problem: evaluate bench strength and substitution decisions
-- ------------------------------------------------------------
SELECT c.country_name, p.player_name, g.match_no,
       io.time_in_out                  AS minute_subbed_on,
       CAST(g.goal_time AS SIGNED)     AS goal_minute,
       CAST(g.goal_time AS SIGNED) - io.time_in_out AS minutes_to_score
FROM goal_details g
JOIN player_in_out io ON g.match_no = io.match_no
                     AND g.player_id = io.player_id
                     AND io.in_out = 'I'
JOIN player_mast p    ON g.player_id = p.player_id
JOIN soccer_country c ON g.team_id = c.country_id
WHERE g.goal_type <> 'O'
  AND CAST(g.goal_time AS SIGNED) >= io.time_in_out   -- data-quality guard
ORDER BY minutes_to_score;

-- ------------------------------------------------------------
-- A8. Squad age vs how far teams went
-- Problem: does experience help? Map each team's furthest stage to squad age
-- ------------------------------------------------------------
WITH furthest AS (
    SELECT team_id,
           MAX(CASE play_stage WHEN 'G' THEN 1 WHEN 'R' THEN 2 WHEN 'Q' THEN 3
                               WHEN 'S' THEN 4 WHEN 'F' THEN 5 END) AS stage_level
    FROM match_details
    GROUP BY team_id
),
squad AS (
    SELECT team_id, ROUND(AVG(age), 1) AS avg_age
    FROM player_mast
    GROUP BY team_id
)
SELECT CASE f.stage_level WHEN 1 THEN '1. Group stage' WHEN 2 THEN '2. Round of 16'
                          WHEN 3 THEN '3. Quarter-final' WHEN 4 THEN '4. Semi-final'
                          ELSE '5. Final' END     AS furthest_stage,
       COUNT(*)                                   AS teams,
       ROUND(AVG(s.avg_age), 1)                   AS avg_squad_age
FROM furthest f
JOIN squad s ON f.team_id = s.team_id
GROUP BY f.stage_level
ORDER BY f.stage_level;

-- ------------------------------------------------------------
-- A9. Clubs supplying the most players (scouting view)
-- ------------------------------------------------------------
SELECT playing_club,
       COUNT(*)                         AS players,
       COUNT(DISTINCT team_id)          AS national_teams
FROM player_mast
GROUP BY playing_club
ORDER BY players DESC
LIMIT 10;

-- ------------------------------------------------------------
-- A10. Top scorer(s) for every team (ties shown)
-- Problem: per-team leaderboard using RANK() OVER (PARTITION BY ...)
-- ------------------------------------------------------------
WITH scorer_goals AS (
    SELECT g.team_id, g.player_id, COUNT(*) AS goals,
           RANK() OVER (PARTITION BY g.team_id ORDER BY COUNT(*) DESC) AS rn
    FROM goal_details g
    WHERE g.goal_type <> 'O'
    GROUP BY g.team_id, g.player_id
)
SELECT c.country_name, p.player_name, sg.goals
FROM scorer_goals sg
JOIN soccer_country c ON sg.team_id = c.country_id
JOIN player_mast p    ON sg.player_id = p.player_id
WHERE sg.rn = 1
ORDER BY sg.goals DESC, c.country_name, p.player_name;
