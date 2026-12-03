# Sourced by load-database.sh and run-sql.sh: sets SSL_ARGS for the mysql client.
#
# TiDB Cloud requires TLS and presents a publicly trusted certificate, so the
# operating system's CA bundle verifies it, hostname included. DB_SSL_CA is
# only needed for a server with a private CA.

CA_FILE=""
SSL_ARGS=()

if [ -n "${DB_SSL_CA:-}" ]; then
  CA_FILE="$(mktemp)"
  # The env var may hold literal \n instead of real newlines.
  printf '%b\n' "$DB_SSL_CA" > "$CA_FILE"
  trap 'rm -f "$CA_FILE"' EXIT
  SSL_ARGS=(--ssl-mode=VERIFY_IDENTITY "--ssl-ca=$CA_FILE")
else
  for bundle in /etc/ssl/cert.pem /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt; do
    if [ -f "$bundle" ]; then
      SSL_ARGS=(--ssl-mode=VERIFY_IDENTITY "--ssl-ca=$bundle")
      break
    fi
  done
  # No bundle found: still encrypt, without verifying the server.
  [ ${#SSL_ARGS[@]} -gt 0 ] || SSL_ARGS=(--ssl-mode=REQUIRED)
fi
