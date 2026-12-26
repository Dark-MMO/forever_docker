#!/bin/bash
# One-shot: creates and fills the shared "playerbot" database. Does nothing in an image built without bots.
set -euo pipefail

if [ ! -d /opt/trinitycore/etc/worldserver.conf.d.image ]; then
    echo "[bots-db] this image has no player bots: nothing to do"
    exit 0
fi

: "${DB_HOST:=mysql}" "${DB_PORT:=3306}" "${DB_USER:=trinity}"
: "${MYSQL_ROOT_PASSWORD:?MYSQL_ROOT_PASSWORD must be set}"
SQL=/src/TrinityCore/sql/playerbot_shared

q() { MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -h"$DB_HOST" -P"$DB_PORT" -uroot -N -B "$@"; }

until q -e "SELECT 1" >/dev/null 2>&1; do sleep 2; done

done_marker=$(q -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='playerbot' AND table_name='docker_import_done'")
if [ "$done_marker" = 0 ]; then
    tables=$(q -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='playerbot'")
    if [ "$tables" != 0 ]; then
        echo "[bots-db] ERROR: database 'playerbot' is half imported or was made by hand."
        echo "[bots-db] If it holds nothing you need, run DROP DATABASE playerbot; and start again."
        exit 1
    fi
    echo "[bots-db] importing the shared bot database..."
    q < "$SQL/playerbot_shared_schema.sql"
    q playerbot < "$SQL/playerbot_shared_data.sql"
    q -e "CREATE TABLE playerbot.docker_import_done (at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)"
fi
q -e "GRANT ALL PRIVILEGES ON playerbot.* TO '${DB_USER}'@'%'"
echo "[bots-db] ready"
