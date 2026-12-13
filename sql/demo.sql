-- Заполнение пустой демонстрационной базы.
BEGIN;

SET SESSION AUTHORIZATION security;

DO $$
BEGIN
	IF EXISTS (SELECT 1 FROM mail.scores)
		OR EXISTS (SELECT 1 FROM mail.queue)
	THEN
		RAISE EXCEPTION
			'Демонстрационные данные добавляются только в пустой журнал без заявок';
	END IF;

	PERFORM mail.add_event(
		'employee',
		'it@example.com',
		'Заявка ИТ',
		'2026-11-28 10:00:00+00'
	);

	PERFORM mail.add_event(
		'employee',
		'it@example.com',
		'Уточнение',
		'2026-11-28 10:01:00+00'
	);

	PERFORM mail.add_event(
		'employee',
		'team@example.org',
		'Отчёт',
		'2026-11-28 10:02:00+00'
	);

	PERFORM mail.add_event(
		'employee2',
		'it@example.com',
		'Вопрос',
		'2026-11-28 10:03:00+00'
	);

	PERFORM mail.add_event(
		'employee',
		'it@example.com',
		'Ответ',
		'2026-11-28 10:04:00+00'
	);
END;
$$;

COMMIT;