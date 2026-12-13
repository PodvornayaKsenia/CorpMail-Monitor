WITH selected AS (
	SELECT a.id AS first_id, b.id AS second_id
	FROM mail.reports a
	JOIN mail.reports b ON b.id <> a.id
		AND b.selection = a.selection
		AND b.rule_version = a.rule_version
		AND b.end_day - b.start_day = a.end_day - a.start_day
	WHERE a.id = :first AND b.id = :second
)
SELECT
	to_char(r.start_day, 'DD.MM.YYYY') || ' — ' || to_char(r.end_day, 'DD.MM.YYYY'),
	r.selection,
	count(s.event_id),
	count(*) FILTER (WHERE s.risk >= 80),
	r.id
FROM selected
JOIN mail.reports r ON r.id IN (first_id, second_id)
LEFT JOIN mail.report_rows s ON r.id = s.report_id
GROUP BY r.id
ORDER BY r.start_day, r.created, r.id;
