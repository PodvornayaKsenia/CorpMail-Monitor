SELECT
	id,
	to_char(start_day, 'DD.MM.YYYY'),
	to_char(end_day, 'DD.MM.YYYY'),
	to_char(created AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS.MS'),
	author
FROM mail.reports
WHERE rule_version = 2
	AND selection = 0
	AND id <> :key
ORDER BY created DESC, id DESC;