\getenv e1 E1_PASSWORD
\getenv e2 E2_PASSWORD
\getenv ib IB_PASSWORD

BEGIN;

SET password_encryption = 'scram-sha-256';

CREATE ROLE employee
	LOGIN
	PASSWORD :'e1'
	IN ROLE mail_employee;

CREATE ROLE employee2
	LOGIN
	PASSWORD :'e2'
	IN ROLE mail_employee;

CREATE ROLE security
	LOGIN
	PASSWORD :'ib'
	IN ROLE mail_security;

ALTER ROLE employee SET statement_timeout = '8s';
ALTER ROLE employee2 SET statement_timeout = '8s';
ALTER ROLE security SET statement_timeout = '8s';

ALTER ROLE employee SET lock_timeout = '3s';
ALTER ROLE employee2 SET lock_timeout = '3s';
ALTER ROLE security SET lock_timeout = '3s';

INSERT INTO mail.accounts
VALUES
	('employee', 'employee@example.com'),
	('employee2', 'employee2@example.com'),
	('security', 'security@example.com');

COMMIT;