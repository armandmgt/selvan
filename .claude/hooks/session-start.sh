#!/bin/bash
# Cloud sessions only: the environment's setup script installs Ruby, gems and
# Postgres 17 + PostGIS when a container is built, but a resumed container has
# no running database and the shell finds the image's Ruby, not mise's.
set -euo pipefail

if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  exit 0
fi

cd "${CLAUDE_PROJECT_DIR:-.}"

shims="$HOME/.local/share/mise/shims"
export PATH="$shims:$PATH"
if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
  # psql (structure loads, `db:prepare`) reads these; database.yml has its own defaults.
  echo "export PATH=\"$shims:\$PATH\" PGHOST=localhost PGUSER=selvan PGPASSWORD=password" >> "$CLAUDE_ENV_FILE"
fi
export PGHOST=localhost PGUSER=selvan PGPASSWORD=password

# Ruby at the version mise.toml pins.
mise trust -q
ruby -v | grep -q "$(mise current ruby)" || mise install ruby

# Gems: only when the Gemfile, the lockfile or this script changed.
gem_hashes="$(ruby -e 'print Gem.dir')/.selvan-session-start.sha256"
if ! sha256sum --check --status "$gem_hashes" 2>/dev/null; then
  rm -f "$gem_hashes"
  bundle install --quiet
  sha256sum .claude/hooks/session-start.sh Gemfile Gemfile.lock > "$gem_hashes"
fi

# The vendored FIT parser: the app won't boot without its native extension.
if [ ! -f lib/ruby_fit/lib/ruby_fit/ruby_fit.so ]; then
  (cd lib/ruby_fit && bundle install --quiet && bundle exec rake compile >/dev/null)
fi

# Postgres doesn't survive a resume.
if ! pg_lsclusters -h 17 main | grep -q online; then
  pg_ctlcluster 17 main start
fi

# Test database: only when the schema or this script changed. The hash lives in
# the cluster's data directory, so a new cluster loads the schema again.
db_hashes=/var/lib/postgresql/17/main/.selvan-session-start.sha256
if ! sha256sum --check --status "$db_hashes" 2>/dev/null; then
  rm -f "$db_hashes"
  RAILS_ENV=test bin/rails db:prepare >/dev/null
  sha256sum .claude/hooks/session-start.sh db/structure.sql > "$db_hashes"
fi
