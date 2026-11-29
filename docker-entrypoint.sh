#!/bin/sh
# Container entrypoint — makes a fresh deployment self-bootstrapping.
#
# On every container start: wait for the database, apply migrations, run the
# idempotent `bootstrap` (operator superuser from env, ingestion group + its
# permissions, city gazetteer, and optional sample data when LOAD_SAMPLE_DATA
# is enabled), then hand off to the command (gunicorn in prod, runserver via
# the dev compose override).
#
# APP_ENV (default: "production") controls verbosity: when set to "quality" or
# "development", management commands run with higher verbosity and gunicorn
# starts with `--log-level debug --access-logfile - --error-logfile -`.
#
# One-off jobs (e.g. `docker run --rm <image> python manage.py shell`) can
# skip the tasks with ENTRYPOINT_SKIP_TASKS=1 so they don't touch the DB.
set -e

APP_ENV_NORM=$(printf '%s' "${APP_ENV:-production}" | tr '[:upper:]' '[:lower:]')
VERBOSE=0
if [ "$APP_ENV_NORM" = "quality" ] || [ "$APP_ENV_NORM" = "development" ]; then
    VERBOSE=1
fi

if [ "${ENTRYPOINT_SKIP_TASKS:-0}" = "1" ]; then
    echo "[entrypoint] ENTRYPOINT_SKIP_TASKS=1 — skipping tasks, starting: $*"
    exec "$@"
fi

if [ "$VERBOSE" = "1" ]; then
    echo "[entrypoint] Verbose mode active (APP_ENV=${APP_ENV_NORM}, LOAD_SAMPLE_DATA=${LOAD_SAMPLE_DATA:-False}, DEBUG=${DEBUG:-False})"
    MIGRATE_VERBOSITY="-v 2"
    BOOTSTRAP_VERBOSITY="-v 2"
else
    MIGRATE_VERBOSITY=""
    BOOTSTRAP_VERBOSITY=""
fi

# Fresh hosts race the database container's startup; retry bounded instead of
# crash-looping (some hosters give up on a container after N failed starts).
echo "[entrypoint] Applying database migrations..."
attempt=0
# shellcheck disable=SC2086
until python manage.py migrate --noinput $MIGRATE_VERBOSITY; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 30 ]; then
        echo "[entrypoint] Database not reachable after 30 attempts; giving up." >&2
        exit 1
    fi
    echo "[entrypoint] Database not ready yet; retrying in 2s..."
    sleep 2
done

echo "[entrypoint] Running bootstrap (idempotent: superuser, ingestion group, cities, optional sample data)..."
# shellcheck disable=SC2086
python manage.py bootstrap $BOOTSTRAP_VERBOSITY

if [ "$VERBOSE" = "1" ] && [ "${1:-}" = "gunicorn" ]; then
    echo "[entrypoint] Bootstrap complete. Starting verbose gunicorn: $* --log-level debug --access-logfile - --error-logfile -"
    exec "$@" --log-level debug --access-logfile - --error-logfile -
fi

echo "[entrypoint] Bootstrap complete. Starting: $*"
exec "$@"
