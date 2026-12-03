-- Restricted account used to run student queries.
--
-- Student SQL already runs inside a read-only transaction with a timeout, but a
-- separate account with SELECT-only grants and no access at all to `databaas`
-- means a student can never read or change the assignments and submissions,
-- whatever they submit.
--
-- The account name and password are filled in from STUDENT_DB_USER and
-- STUDENT_DB_PASSWORD in .env when this file is run through scripts/run-sql.sh,
-- so neither is stored here:
--
--   ./scripts/run-sql.sh sql/02-student-user.sql
--
-- TiDB Cloud Starter requires every user name to start with the cluster's
-- prefix, the part before the dot in DB_USER (for example
-- `3xQs1Bu5VKDDVNE.nakijk_student`). Set STUDENT_DB_USER accordingly.

CREATE USER IF NOT EXISTS '${STUDENT_DB_USER}'@'%' IDENTIFIED BY '${STUDENT_DB_PASSWORD}';
-- CREATE USER IF NOT EXISTS leaves an existing account untouched, so set the
-- password explicitly: re-running this file then also rotates it.
ALTER USER '${STUDENT_DB_USER}'@'%' IDENTIFIED BY '${STUDENT_DB_PASSWORD}';

GRANT SELECT ON `fun4all`.*             TO '${STUDENT_DB_USER}'@'%';
GRANT SELECT ON `muziekscholen`.*       TO '${STUDENT_DB_USER}'@'%';
GRANT SELECT ON `outerspace`.*          TO '${STUDENT_DB_USER}'@'%';
GRANT SELECT ON `studentactiviteiten`.* TO '${STUDENT_DB_USER}'@'%';
GRANT SELECT ON `muziekstukken`.*       TO '${STUDENT_DB_USER}'@'%';
GRANT SELECT ON `ruimtereis`.*          TO '${STUDENT_DB_USER}'@'%';
GRANT SELECT ON `employees`.*           TO '${STUDENT_DB_USER}'@'%';

-- Deliberately no grant on `databaas`.

FLUSH PRIVILEGES;
