# Rewrites a mysqldump so it loads into TiDB Cloud with the same behaviour as
# the MySQL servers it came from. Used by scripts/load-database.sh and
# scripts/import-dump.sh:
#
#   sed -E -f scripts/tidb-compat.sed dump.sql | mysql ...
#
# DEFINER clauses name accounts that do not exist here, and setting another
# definer needs SUPER, which a managed service does not hand out.
s/DEFINER=`[^`]*`@`[^`]*`//g
s/SQL SECURITY DEFINER/SQL SECURITY INVOKER/g

# TiDB ignores LOCK TABLES unless table locks are switched on server-side, and
# a dump does not need them on a fresh load.
/^(UN)?LOCK TABLES/d

# The practice tables are latin1 (latin1_swedish_ci) or utf8mb3
# (utf8mb3_general_ci) on MySQL: both compare text case-insensitively, so
# `WHERE naam = 'jan'` also finds 'Jan'. TiDB only offers latin1_bin for
# latin1, which is case-sensitive and would fail queries that work in MySQL.
# Move them to utf8mb4_general_ci, which keeps the case-insensitive comparison.
s/CHARSET=(latin1|utf8mb3|utf8)( COLLATE=[a-z0-9_]+)?([ ;,]|$)/CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci\3/g
s/CHARACTER SET (latin1|utf8mb3|utf8)( COLLATE [a-z0-9_]+)?([ ,]|$)/CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci\3/g
