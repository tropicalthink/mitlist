package householdtime

// SQL is household_time_zone(group) written out where a query reads it, group
// being the household's id there ("$1", "g.id"): Postgres plans the function's
// own body anew each time a query calls it, half a millisecond on every
// opening of a tab. The function is for migrations and jobs; a test holds the
// two to the same answers.
func SQL(group string) string {
	return `COALESCE(
		(SELECT zg.time_zone FROM groups zg WHERE zg.id = ` + group + `),
		(SELECT zu.time_zone FROM group_memberships zm JOIN users zu ON zu.id = zm.user_id
		 WHERE zm.group_id = ` + group + ` AND zm.left_at IS NULL AND zu.time_zone IS NOT NULL
		 GROUP BY zu.time_zone ORDER BY count(*) DESC, min(zm.joined_at) LIMIT 1),
		'UTC')`
}
