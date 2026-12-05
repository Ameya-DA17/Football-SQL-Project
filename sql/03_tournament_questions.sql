-- ============================================================
-- 03. Tournament questions — core SQL (joins, subqueries, grouping)
-- ============================================================
USE soccer_db;

-- Q1. Which country hosted EURO 2016?
SELECT DISTINCT c.country_name AS host_country
FROM soccer_venue v
JOIN soccer_city ci   ON v.city_id = ci.city_id
JOIN soccer_country c ON ci.country_id = c.country_id;

-- Q2. Teams that scored only one goal in the whole tournament
SELECT c.country_name AS team, t.team_group, t.goal_for
FROM soccer_team t
JOIN soccer_country c ON t.team_id = c.country_id
WHERE t.goal_for = 1
ORDER BY team;

-- Q3. Cards received by each country (most first)
SELECT c.country_name,
       COUNT(*)                                     AS total_cards,
       SUM(CASE WHEN pb.sent_off = 'Y' THEN 1 ELSE 0 END) AS red_cards
FROM player_booked pb
JOIN soccer_country c ON pb.team_id = c.country_id
GROUP BY c.country_name
ORDER BY total_cards DESC;

-- Q4. Matches with no stoppage time in the first half
SELECT md.match_no, c.country_name
FROM match_mast m
JOIN match_details md ON m.match_no = md.match_no
JOIN soccer_country c ON md.team_id = c.country_id
WHERE m.stop1_sec = 0;

-- Q5. Team(s) that conceded the most goals
SELECT c.country_name, t.team_group, t.match_played, t.won, t.lost, t.goal_for, t.goal_agnst
FROM soccer_team t
JOIN soccer_country c ON t.team_id = c.country_id
WHERE t.goal_agnst = (SELECT MAX(goal_agnst) FROM soccer_team);

-- Q6. Goals per player in normal time (NT), highest first
SELECT p.player_name, c.country_name, COUNT(*) AS goals
FROM goal_details g
JOIN player_mast p    ON g.player_id = p.player_id
JOIN soccer_country c ON g.team_id = c.country_id
WHERE g.goal_schedule = 'NT'
GROUP BY p.player_name, c.country_name
ORDER BY goals DESC, p.player_name;

-- Q7. Top scorer(s) of the tournament (ties included)
SELECT player_name, country_name, goals
FROM (
    SELECT p.player_name, c.country_name, COUNT(*) AS goals,
           RANK() OVER (ORDER BY COUNT(*) DESC) AS goal_rank
    FROM goal_details g
    JOIN player_mast p    ON g.player_id = p.player_id
    JOIN soccer_country c ON g.team_id = c.country_id
    WHERE g.goal_type <> 'O'                    -- exclude own goals
    GROUP BY p.player_id, p.player_name, c.country_name
) ranked
WHERE goal_rank = 1;

-- Q8. Who scored in the final?
SELECT p.player_name, p.jersey_no, c.country_name, g.goal_time
FROM goal_details g
JOIN player_mast p    ON g.player_id = p.player_id
JOIN soccer_country c ON g.team_id = c.country_id
WHERE g.play_stage = 'F';

-- Q9. Matches played at each venue
SELECT v.venue_name, ci.city, COUNT(m.match_no) AS matches
FROM soccer_venue v
JOIN soccer_city ci ON v.city_id = ci.city_id
JOIN match_mast m   ON v.venue_id = m.venue_id
GROUP BY v.venue_name, ci.city
ORDER BY v.venue_name;

-- Q10. Goalless draws in the group stage
SELECT md.match_no, c.country_name
FROM match_details md
JOIN soccer_country c ON md.team_id = c.country_id
WHERE md.play_stage = 'G' AND md.goal_score = 0 AND md.win_lose = 'D'
ORDER BY md.match_no;

-- Q11. Matches played by each goalkeeper
SELECT c.country_name, p.player_name, COUNT(*) AS matches_as_gk
FROM match_details md
JOIN soccer_country c ON md.team_id = c.country_id
JOIN player_mast p    ON md.player_gk = p.player_id
GROUP BY c.country_name, p.player_name
ORDER BY matches_as_gk DESC, c.country_name;

-- Q12. First player sent off in the tournament
SELECT pb.match_no, c.country_name, p.player_name, p.jersey_no,
       pb.play_half, pb.booking_time AS minute
FROM player_booked pb
JOIN player_mast p    ON pb.player_id = p.player_id
JOIN soccer_country c ON pb.team_id = c.country_id
WHERE pb.sent_off = 'Y'
ORDER BY pb.match_no, pb.play_half, pb.booking_time
LIMIT 1;

-- Q13. Match(es) with the 2nd-highest 2nd-half stoppage time
WITH ranked AS (
    SELECT match_no, stop2_sec,
           DENSE_RANK() OVER (ORDER BY stop2_sec DESC) AS rnk
    FROM match_mast
)
SELECT r.match_no, c.country_name, r.stop2_sec AS stoppage_seconds
FROM ranked r
JOIN match_details md ON r.match_no = md.match_no
JOIN soccer_country c ON md.team_id = c.country_id
WHERE r.rnk = 2;

-- Q14. Venue(s) where the most goals were scored
WITH venue_goals AS (
    SELECT v.venue_name, COUNT(*) AS goals,
           RANK() OVER (ORDER BY COUNT(*) DESC) AS rnk
    FROM goal_details g
    JOIN match_mast m   ON g.match_no = m.match_no
    JOIN soccer_venue v ON m.venue_id = v.venue_id
    GROUP BY v.venue_name
)
SELECT venue_name, goals FROM venue_goals WHERE rnk = 1;
