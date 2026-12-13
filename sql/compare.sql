SELECT
	to_char(r.start_day, 'DD.MM.YYYY') || ' — ' ||
		to_char(r.end_day, 'DD.MM.YYYY'),
	r.end_day - r.start_day,
	count(s.event_id),
	count(s.event_id) FILTER (WHERE s.risk >= 80)
FROM mail.reports r
LEFT JOIN mail.report_rows s ON r.id = s.report_id
WHERE r.id IN (:first, :second)
	AND r.rule_version = 2
	AND r.selection = 0
GROUP BY r.id
ORDER BY r.start_day, r.id;
