-- Years of households in the shape production has them: old rows, people who
-- left, guests merged into members, deleted accounts, big households, and
-- lists, chores and expenses nobody tidied. Run on the live version's schema.
-- TestMigratingUnderLoad puts the number of accounts in for the colon-word.
BEGIN;
SET LOCAL session_replication_role = replica; -- the rows are consistent; skip the checks

CREATE TEMP TABLE p ON COMMIT DROP AS
SELECT n, uuid_generate_v4() AS id FROM generate_series(1, :people) n;
CREATE UNIQUE INDEX ON p (n);
INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, is_guest, created_at, deleted_at, guest_last_seen_at, guest_locked_at, guest_retired_at, last_active_at, language, time_zone)
SELECT id,
       CASE WHEN n % 17 = 0 THEN 'deleted+' || id || '@invalid' WHEN n % 3 = 0 THEN 'guest+' || id || '@guest.invalid' ELSE 'Person.' || n || '@example.com' END,
       CASE WHEN n % 3 = 0 THEN '' ELSE 'x' END,
       CASE WHEN n % 17 = 0 THEN 'Deleted' WHEN n % 41 = 0 THEN '' WHEN n % 29 = 0 THEN repeat('Maximilian-', 8) ELSE 'P' || n END, '',
       n % 17 <> 0, n % 3 <> 0, n % 3 = 0,
       now() - (n % 900) * interval '1 day',
       CASE WHEN n % 17 = 0 THEN now() - interval '40 days' END,
       CASE WHEN n % 3 = 0 THEN now() - (n % 300) * interval '1 day' END,
       CASE WHEN n % 3 = 0 AND n % 300 > 30 THEN now() - interval '10 days' END,
       CASE WHEN n % 51 = 0 THEN now() - interval '31 days' END,
       now() - (n % 200) * interval '1 day',
       (ARRAY['en','de','fr','es','nl',NULL])[1 + n % 6], (ARRAY['Europe/Amsterdam','America/New_York',NULL,'Asia/Kathmandu'])[1 + n % 4]
FROM p;

-- One household in 500 has 40 people, the rest 1 to 5.
CREATE TEMP TABLE g ON COMMIT DROP AS
SELECT n, uuid_generate_v4() AS id, CASE WHEN n % 500 = 0 THEN 40 ELSE 1 + n % 5 END AS size FROM generate_series(1, :people / 4) n;
CREATE TEMP TABLE m ON COMMIT DROP AS
SELECT DISTINCT ON (g.id, p.id) g.id AS group_id, g.n AS gn, p.id AS user_id, k,
       (k > 1 AND (g.n + k) % 6 = 0) AS gone, (k > 1 AND (g.n + k) % 18 = 0) AS merged
FROM g CROSS JOIN LATERAL generate_series(1, g.size) k JOIN p ON p.n = 1 + (g.n * 7 + k * 13) % :people;
CREATE TEMP TABLE first ON COMMIT DROP AS SELECT group_id, (array_agg(user_id ORDER BY k))[1] AS user_id, array_agg(user_id ORDER BY k) AS everyone FROM m GROUP BY 1;
CREATE UNIQUE INDEX ON first (group_id);
INSERT INTO groups (id, name, created_by, currency, time_zone, created_at)
SELECT g.id, 'Home ' || n, f.user_id, (ARRAY['EUR','USD','JPY','GBP'])[1 + n % 4], (ARRAY['Europe/Amsterdam',NULL,'America/New_York'])[1 + n % 3], now() - (n % 900) * interval '1 day'
FROM g JOIN first f ON f.group_id = g.id;
INSERT INTO group_memberships (group_id, user_id, role, joined_at, first_joined_at, left_at, merged_into)
SELECT m.group_id, m.user_id, CASE WHEN k = 1 THEN 'admin' ELSE 'member' END, now() - (gn % 900) * interval '1 day', CASE WHEN gn % 2 = 0 THEN now() - (gn % 900) * interval '1 day' END,
       CASE WHEN gone THEN now() - interval '5 days' END, CASE WHEN merged THEN f.user_id END
FROM m JOIN first f USING (group_id);

CREATE TEMP TABLE l ON COMMIT DROP AS SELECT uuid_generate_v4() AS id, g.id AS group_id, k FROM g CROSS JOIN generate_series(1, 4) k;
INSERT INTO lists (id, group_id, name, type, created_at, archived_at)
SELECT id, group_id, 'List ' || k, CASE k WHEN 4 THEN '' WHEN 3 THEN 'todo' ELSE 'shopping' END, now() - k * interval '90 days', CASE WHEN k = 3 THEN now() END FROM l;
INSERT INTO list_items (list_id, name, quantity, checked, position, deleted_at, created_at, added_by, price_cents)
SELECT l.id, 'thing ' || i, i % 7, i % 3 = 0, i, CASE WHEN i % 5 = 0 THEN now() END, now() - i * interval '3 days', f.user_id, CASE WHEN i % 4 = 0 THEN i * 10 END
FROM l JOIN first f USING (group_id) CROSS JOIN generate_series(1, 40) i;

CREATE TEMP TABLE e ON COMMIT DROP AS SELECT uuid_generate_v4() AS id, g.id AS group_id, i FROM g CROSS JOIN generate_series(1, 30) i;
INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at)
SELECT e.id, e.group_id, f.everyone[1 + i % cardinality(f.everyone)], 100 * i * cardinality(f.everyone), 100 * i * cardinality(f.everyone), 'spent ' || i, 'groceries', 'EUR', now() - i * interval '20 days', now() - i * interval '20 days'
FROM e JOIN first f USING (group_id);
INSERT INTO splits (expense_id, user_id, amount, group_id) SELECT e.id, u, 100 * i, e.group_id FROM e JOIN first f USING (group_id), unnest(f.everyone) u;

CREATE TEMP TABLE r ON COMMIT DROP AS SELECT uuid_generate_v4() AS id, g.id AS group_id FROM g;
INSERT INTO recipes (id, user_id, title, group_id, visibility) SELECT r.id, f.user_id, 'Soup', r.group_id, 'household' FROM r JOIN first f USING (group_id);
INSERT INTO meal_plans (group_id, date, slot, recipe_id, cook_user_id, kind, note, created_at)
SELECT r.group_id, current_date - d, 'dinner', CASE WHEN d % 5 <> 0 THEN r.id END, CASE WHEN d % 3 = 0 THEN f.user_id END,
       CASE WHEN d % 5 = 0 THEN 'out' ELSE 'recipe' END, CASE WHEN d % 5 = 0 THEN 'Thai' END, now() - d * interval '1 day'
FROM r JOIN first f USING (group_id) CROSS JOIN generate_series(-7, 120) d;

CREATE TEMP TABLE c ON COMMIT DROP AS SELECT uuid_generate_v4() AS id, g.id AS group_id, k FROM g CROSS JOIN generate_series(1, 5) k;
INSERT INTO chores (id, group_id, name, rotation_type, frequency, start_date, assignment_config, is_active)
SELECT c.id, c.group_id, 'chore ' || k, 'round-robin', 'weekly', now() - interval '300 days', f.everyone, k <> 5 FROM c JOIN first f USING (group_id);
CREATE TEMP TABLE a ON COMMIT DROP AS SELECT uuid_generate_v4() AS id, c.id AS chore_id, c.group_id, w FROM c CROSS JOIN generate_series(0, 20) w;
INSERT INTO chore_assignments (id, chore_id, user_id, status, due_date, completed_at)
SELECT a.id, chore_id, f.everyone[1 + w % cardinality(f.everyone)], CASE WHEN w = 0 THEN 'pending' ELSE 'completed' END, now() + interval '1 day' - w * interval '7 days', CASE WHEN w > 0 THEN now() - w * interval '7 days' END
FROM a JOIN first f USING (group_id);
INSERT INTO chore_completions (assignment_id, completed_by, completed_at, group_id)
SELECT a.id, f.everyone[1 + w % cardinality(f.everyone)], now() - w * interval '7 days', a.group_id FROM a JOIN first f USING (group_id) WHERE w > 0;
INSERT INTO pinwall_posts (group_id, user_id, content, created_at) SELECT g.id, f.user_id, repeat('note ', k), now() - k * interval '30 days' FROM g JOIN first f ON f.group_id = g.id CROSS JOIN generate_series(1, 6) k;
INSERT INTO notifications (user_id, type, title, body, created_at, group_id) SELECT f.user_id, 'list_updated', 'x', 'y', now() - k * interval '10 days', g.id FROM g JOIN first f ON f.group_id = g.id CROSS JOIN generate_series(1, 20) k;
COMMIT;
ANALYZE;
