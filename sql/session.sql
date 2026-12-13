SELECT
	session_user,
	pg_has_role(session_user, 'mail_security', 'member'),
	session_user = 'security_admin'
WHERE pg_has_role(session_user, 'mail_employee', 'member')
	OR pg_has_role(session_user, 'mail_security', 'member');