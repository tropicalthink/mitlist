-- The seeded household reads as if it had lived there for weeks.
begin;
create temp table home as select id from groups order by created_at desc limit 1;
update expenses set created_at = date, updated_at = date where group_id = (select id from home);
update group_memberships set joined_at = now() - interval '94 days', first_joined_at = now() - interval '94 days' where group_id = (select id from home);
update groups set created_at = now() - interval '94 days' where id = (select id from home);
update pinwall_posts set created_at = now() - interval '1 day' where group_id = (select id from home);
update recipes set created_at = now() - interval '40 days' where group_id = (select id from home);
update meal_plans set created_at = now() - interval '2 days' where group_id = (select id from home);
update chores set created_at = now() - interval '60 days' where group_id = (select id from home);
update chore_assignments a set due_date = date_trunc('day', now() at time zone 'Europe/Berlin') at time zone 'Europe/Berlin' + d.days * interval '1 day'
  from chores c join (values ('Take out the bins', 0), ('Clean the bathroom', 1), ('Vacuum the hall', 2), ('Water the plants', 2), ('Mop the kitchen', 4)) d(name, days) on d.name = c.name
  where a.chore_id = c.id and c.group_id = (select id from home);
commit;
