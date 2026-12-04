#!/bin/sh
# Todo lo que habla con la base de datos pasa por aquí.
#
# La base NO vive en el MySQL del host: vive en el volumen del contenedor "db".
# Por eso hay que entrar por "docker compose exec". Los comandos db:* de
# package.json apuntaban al host con "-u presupuesto -p" y lo único que daban
# era "access denied": ese usuario solo existe dentro de la red de Docker.
#
#   bin/db.sh estado            conteos y comprobación de incoherencias
#   bin/db.sh seed              reaplica db/seed.sql (es idempotente)
#   bin/db.sh volcado           escribe el volcado SQL en la salida estándar
#   bin/db.sh consola           cliente mysql interactivo
#   bin/db.sh sql "SELECT ..."  una consulta suelta
#
# Dos cosas que no son opcionales:
#
#   MYSQL_PWD en vez de -p, para que la contraseña no aparezca en la lista de
#   procesos del host.
#
#   --no-tablespaces en mysqldump. Sin él, MySQL 8 intenta leer
#   INFORMATION_SCHEMA.FILES, necesita el privilegio PROCESS que este usuario
#   no tiene, y aborta dejando un volcado con estructura y sin datos. Esta es
#   la única invocación a mysqldump del proyecto, a propósito: cuando había
#   dos, una se quedó sin este flag y nadie se enteró.
#
# Requiere pertenecer al grupo docker (sudo usermod -aG docker "$USER", y
# volver a entrar). Si no, da "permission denied" en el socket de Docker.

set -eu
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "falta el fichero .env" >&2; exit 1; }

dato() { grep "^$1=" .env | head -1 | cut -d= -f2-; }
CLAVE=$(dato DB_PASS)
BASE=$(dato DB_NAME)
USUARIO=$(dato DB_USER)
[ -n "$CLAVE" ] && [ -n "$BASE" ] && [ -n "$USUARIO" ] || {
  echo "el .env no tiene DB_PASS, DB_NAME y DB_USER" >&2; exit 1; }

# -T porque no hay terminal: estos comandos se usan también desde cron.
en_db() { docker compose exec -T -e MYSQL_PWD="$CLAVE" db "$@"; }

case "${1:-}" in

  estado)
    en_db mysql -u "$USUARIO" "$BASE" --table -e "
      SELECT origen, estado, COUNT(*) n, ROUND(SUM(importe),2) suma
        FROM movimientos GROUP BY origen, estado;
      SELECT COUNT(*) categorias FROM categorias;
      SELECT COUNT(*) reglas FROM reglas;
      SELECT COUNT(*) incoherencias FROM v_incoherencias;"
    ;;

  seed)
    en_db mysql -u "$USUARIO" "$BASE" < db/seed.sql
    echo "db/seed.sql aplicado"
    ;;

  volcado)
    en_db mysqldump -u "$USUARIO" --single-transaction --no-tablespaces "$BASE"
    ;;

  consola)
    # Sin -T: aquí sí hace falta terminal.
    docker compose exec -e MYSQL_PWD="$CLAVE" db mysql -u "$USUARIO" "$BASE"
    ;;

  sql)
    [ $# -ge 2 ] || { echo 'uso: bin/db.sh sql "SELECT ..."' >&2; exit 1; }
    en_db mysql -u "$USUARIO" "$BASE" --table -e "$2"
    ;;

  *)
    cat >&2 <<'AYUDA'
uso: bin/db.sh <orden>

  estado            conteos y comprobación de incoherencias
  seed              reaplica db/seed.sql (es idempotente)
  volcado           escribe el volcado SQL en la salida estándar
  consola           cliente mysql interactivo
  sql "SELECT ..."  una consulta suelta
AYUDA
    exit 1
    ;;

esac
