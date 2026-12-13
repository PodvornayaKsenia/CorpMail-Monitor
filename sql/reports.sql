SELECT
	id,
	author,
	to_char(start_day, 'DD.MM.YYYY'),
	to_char(end_day, 'DD.MM.YYYY'),
	to_char(created AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS'),
	rule_version,
	CASE selection
		WHEN 0 THEN 'Все внешние'
		WHEN 1 THEN 'Требуют проверки'
		ELSE 'Высокий риск'
	END
FROM mail.reports
ORDER BY id DESC
LIMIT 101
OFFSET :skip;