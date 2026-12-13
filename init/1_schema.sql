BEGIN;

REVOKE ALL ON DATABASE corp FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

CREATE ROLE mail_employee;
CREATE ROLE mail_security;

GRANT CONNECT ON DATABASE corp TO mail_employee, mail_security;

CREATE SCHEMA mail;
REVOKE ALL ON SCHEMA mail FROM PUBLIC;
GRANT USAGE ON SCHEMA mail TO mail_employee, mail_security;

SET search_path = mail, pg_catalog;

ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

CREATE DOMAIN address AS text
	CHECK (
		length(VALUE) BETWEEN 3 AND 254
		AND length(split_part(VALUE, '@', 1)) <= 64
		AND VALUE !~ '[[:space:][:cntrl:]]'
		AND VALUE ~ '^[A-Za-z0-9_%+-]+([.][A-Za-z0-9_%+-]+)*@[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?([.][A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$'
	);

CREATE DOMAIN title AS text
	CHECK (
		length(trim(VALUE)) BETWEEN 1 AND 200
		AND length(VALUE) <= 200
		AND VALUE !~ '[[:cntrl:]]'
	);

CREATE DOMAIN moment AS timestamptz
	CHECK (
		VALUE BETWEEN '2000-01-01 UTC' AND '2100-12-31 23:59:59 UTC'
	);

CREATE TABLE accounts (
	login name PRIMARY KEY,
	sender address NOT NULL UNIQUE,
	CHECK (lower(split_part(sender, '@', 2)) = 'example.com')
);

CREATE TABLE requests (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	author name NOT NULL REFERENCES accounts,
	recipient address NOT NULL,
	subject title NOT NULL,
	sent moment NOT NULL,
	status text NOT NULL DEFAULT 'На рассмотрении',
	reviewer name REFERENCES accounts,
	decided timestamptz,
	CHECK (status IN ('На рассмотрении', 'Одобрена', 'Отклонена')),
	CHECK (
		(status = 'На рассмотрении') = (reviewer IS NULL)
		AND (reviewer IS NULL) = (decided IS NULL)
	)
);

CREATE TABLE events (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	request_id bigint UNIQUE REFERENCES requests,
	author name NOT NULL REFERENCES accounts,
	recipient address NOT NULL,
	subject title NOT NULL,
	sent moment NOT NULL,
	version integer NOT NULL DEFAULT 1
);

CREATE INDEX events_sender_time ON events (author, sent, id);

CREATE TABLE audit (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	actor name NOT NULL REFERENCES accounts,
	action text NOT NULL,
	object_id bigint NOT NULL,
	logged timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE VIEW journal WITH (security_barrier = true) AS
SELECT
	e.id,
	a.sender,
	e.recipient,
	e.subject,
	e.sent,
	e.version,
	e.author,
	lower(split_part(e.recipient, '@', 2)) <> 'example.com' AS external,
	(
		SELECT count(*)
		FROM events p
		WHERE p.author = e.author
			AND p.sent >= e.sent - interval '10 minutes'
			AND (p.sent, p.id) <= (e.sent, e.id)
	) AS frequency
FROM events e
JOIN accounts a ON a.login = e.author
WHERE e.author = session_user
	OR pg_has_role(session_user, 'mail_security', 'member');

CREATE VIEW scores WITH (security_barrier = true) AS
SELECT
	*,
	(
		CASE
			WHEN external THEN 60
			ELSE 0
		END
		+
		CASE
			WHEN frequency >= 3 THEN 45
			ELSE 0
		END
	) AS risk
FROM journal;

CREATE VIEW queue WITH (security_barrier = true) AS
SELECT
	id,
	author,
	recipient,
	subject,
	sent,
	status,
	reviewer,
	decided
FROM requests
WHERE author = session_user
	OR pg_has_role(session_user, 'mail_security', 'member');

CREATE VIEW staff AS
SELECT login, sender
FROM accounts;

GRANT SELECT ON scores, queue TO mail_employee, mail_security;
GRANT SELECT ON audit, staff TO mail_security;

CREATE FUNCTION submit(r text, s text, t timestamptz)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	result bigint;
BEGIN
	INSERT INTO requests (author, recipient, subject, sent)
	VALUES (session_user, r, s, t)
	RETURNING id INTO result;

	RETURN result;
END;
$$;

CREATE FUNCTION decide(k bigint, approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	item requests%ROWTYPE;
BEGIN
	IF approve IS NULL THEN
		RAISE EXCEPTION 'Требуется решение'
			USING ERRCODE = '22004';
	END IF;

	UPDATE requests
	SET
		status = CASE
			WHEN approve THEN 'Одобрена'
			ELSE 'Отклонена'
		END,
		reviewer = session_user,
		decided = clock_timestamp()
	WHERE id = k
		AND status = 'На рассмотрении'
	RETURNING * INTO item;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Заявка отсутствует или уже рассмотрена'
			USING ERRCODE = 'P0002';
	END IF;

	IF approve THEN
		INSERT INTO events (request_id, author, recipient, subject, sent)
		VALUES (k, item.author, item.recipient, item.subject, item.sent);
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (session_user, item.status || ' заявка', k);
END;
$$;

CREATE FUNCTION add_event(
	owner_login name,
	r text,
	s text,
	t timestamptz
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	result bigint;
BEGIN
	INSERT INTO events (author, recipient, subject, sent)
	VALUES (owner_login, r, s, t)
	RETURNING id INTO result;

	INSERT INTO audit (actor, action, object_id)
	VALUES (session_user, 'Добавлено событие', result);

	RETURN result;
END;
$$;

CREATE FUNCTION edit_event(
	k bigint,
	v integer,
	r text,
	s text,
	t timestamptz
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	UPDATE events
	SET
		recipient = r,
		subject = s,
		sent = t,
		version = version + 1
	WHERE id = k
		AND version = v;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Запись изменилась'
			USING ERRCODE = 'P0002';
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (session_user, 'Изменено событие', k);
END;
$$;

CREATE FUNCTION remove_event(k bigint, v integer)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	DELETE FROM events
	WHERE id = k
		AND version = v;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Запись изменилась'
			USING ERRCODE = 'P0002';
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (session_user, 'Удалено событие', k);
END;
$$;

GRANT EXECUTE ON FUNCTION submit(text, text, timestamptz)
TO mail_employee;

GRANT EXECUTE ON FUNCTION
	decide(bigint, boolean),
	add_event(name, text, text, timestamptz),
	edit_event(bigint, integer, text, text, timestamptz),
	remove_event(bigint, integer)
TO mail_security;

CREATE TABLE reports (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	author name NOT NULL REFERENCES accounts,
	start_day date NOT NULL,
	end_day date NOT NULL,
	created timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE report_rows (
	report_id bigint REFERENCES reports,
	event_id bigint,
	sender text NOT NULL,
	recipient text NOT NULL,
	subject text NOT NULL,
	sent timestamptz NOT NULL,
	risk integer NOT NULL,
	PRIMARY KEY (report_id, event_id)
);

CREATE FUNCTION save_report(first_day date, last_day date)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	result bigint;
BEGIN
	IF first_day IS NULL
		OR last_day IS NULL
		OR first_day > last_day
		OR first_day < '2000-01-01'
		OR last_day > '2100-12-31'
	THEN
		RAISE EXCEPTION 'Проверьте период'
			USING ERRCODE = '22007';
	END IF;

	INSERT INTO reports (author, start_day, end_day)
	VALUES (session_user, first_day, last_day)
	RETURNING id INTO result;

	INSERT INTO report_rows
	SELECT
		result,
		id,
		sender,
		recipient,
		subject,
		sent,
		risk
	FROM scores
	WHERE external
		AND sent >= first_day::timestamp AT TIME ZONE 'UTC'
		AND sent < (last_day + 1)::timestamp AT TIME ZONE 'UTC';

	INSERT INTO audit (actor, action, object_id)
	VALUES (session_user, 'Сохранён отчёт', result);

	RETURN result;
END;
$$;

GRANT SELECT ON reports, report_rows TO mail_security;

GRANT EXECUTE ON FUNCTION save_report(date, date)
TO mail_security;

COMMIT;