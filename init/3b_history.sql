\getenv admin_pass ADMIN_PASSWORD

BEGIN;

SELECT pg_advisory_xact_lock(761420);

SELECT NOT EXISTS (
	SELECT 1 FROM pg_roles WHERE rolname = 'security_admin'
) AS create_admin \gset

\if :create_admin
SET LOCAL password_encryption = 'scram-sha-256';

CREATE ROLE security_admin
	LOGIN
	PASSWORD :'admin_pass'
	IN ROLE mail_security;

ALTER ROLE security_admin SET statement_timeout = '8s';
ALTER ROLE security_admin SET lock_timeout = '3s';

INSERT INTO mail.accounts (login, sender)
VALUES ('security_admin', 'security_admin@example.com');
\endif

CREATE TABLE IF NOT EXISTS mail.history (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	event_id bigint NOT NULL,
	actor name NOT NULL,
	logged timestamptz NOT NULL,
	field text NOT NULL,
	old_value text NOT NULL,
	new_value text NOT NULL
);

CREATE INDEX IF NOT EXISTS history_event ON mail.history (event_id, id);
GRANT SELECT ON mail.history TO mail_security;

CREATE OR REPLACE FUNCTION mail.record_changes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	changed timestamptz := clock_timestamp();
BEGIN
	IF OLD.recipient <> NEW.recipient THEN
		INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
		VALUES (NEW.id, session_user, changed, 'Получатель', OLD.recipient, NEW.recipient);
	END IF;

	IF OLD.subject <> NEW.subject THEN
		INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
		VALUES (NEW.id, session_user, changed, 'Тема', OLD.subject, NEW.subject);
	END IF;

	IF OLD.sent <> NEW.sent THEN
		INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
		VALUES (
			NEW.id, session_user, changed, 'Время (UTC)',
			to_char(OLD.sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS.US'),
			to_char(NEW.sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS.US')
		);
	END IF;

	RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER event_changes
AFTER UPDATE ON mail.events
FOR EACH ROW EXECUTE FUNCTION mail.record_changes();

COMMIT;
