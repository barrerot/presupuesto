# Presupuesto

Sustituye el libro de Excel `Presupuesto_2026`. Importa los movimientos del
banco y de PayPal, los clasifica solo con reglas de texto y los cuadra contra
la previsión anual.

## Cómo está montado

```
bin/
  importar.js      CLI de importación
  servidor.js      API + servidor estático
db/
  schema.sql       tablas y vistas
  seed.sql         categorías y reglas iniciales
  presupuesto.sql  previsión 2026 volcada del Excel
src/
  db.js            pool de MySQL
  importador.js    inserción idempotente + motor de reglas
  parsers/
    parseBanco.js  extracto .xls del banco (BIFF, con columna de saldo)
    parsePaypal.js CSV de actividad de PayPal
public/
  index.html       bandeja: clasificar movimientos y subir extractos
  dashboard.html   ingresos y gastos por mes, mayores gastos, reparto 50/30/20
  anual.html       presupuesto vs real, rejilla editable
  reglas.html      ver, editar y borrar reglas, y reaplicarlas
uploads/           extractos descargados (fuera del repositorio)
copias.sh          volcado diario para el cron
```

### Decisiones que conviene conocer antes de tocar nada

**Signos.** Los movimientos se guardan tal cual los da el banco: ingreso en
positivo, gasto en negativo. El presupuesto sigue el mismo convenio, y por eso
`v_ppto_vs_real` puede restar directamente. Si algún día un importe entra en
positivo siendo gasto, la desviación saldrá del doble.

**Idempotencia.** Cada movimiento lleva un `hash` (SHA-256 de
fecha|concepto|importe|origen) más un `hash_seq` que desempata los que son
legítimamente idénticos el mismo día (dos cafés de 1,50 €). Subir el mismo
extracto veinte veces no duplica nada, así que se puede descargar siempre con
solape.

En PayPal no hace falta: su `Id. de transacción` ya es único y estable.

**`clasif_origen`.** Distingue lo que decidiste a mano (`manual`) de lo que
puso una regla (`regla`). Reclasificar **nunca** toca lo manual. Es la
garantía de que reorganizar reglas no borra tu criterio.

**Traspasos.** Las transferencias entre cuentas propias y los cargos de
financiación de PayPal se marcan como `ignorado` y quedan fuera de ingresos y
gastos. Sin eso, mover dinero de una cuenta a otra aparecería como ingreso.

**PayPal es una cuenta aparte, no una conciliación.** El extracto del banco
solo dice "Recibo Paypal Europe"; la compra real la aporta el CSV de PayPal.
Los cargos del banco se excluyen por regla y el detalle entra del CSV. Si se
importaran los dos, el gasto saldría por duplicado.

## Puesta en marcha desde cero

```bash
npm install
cp .env.example .env      # y rellenar

mysql -u root -p -e "CREATE DATABASE presupuesto CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
mysql -u presupuesto -p presupuesto < db/schema.sql
mysql -u presupuesto -p presupuesto < db/seed.sql
mysql -u presupuesto -p presupuesto < db/presupuesto.sql
```

El orden importa: `seed.sql` referencia categorías por nombre y
`presupuesto.sql` referencia las categorías del seed.

Comprobación: 125 categorías, 104 reglas, 0 reglas sin categoría.

```bash
npm run db:estado
```

## Uso semanal

1. Descargar de la banca electrónica el extracto **de la cuenta** (no el de
   tarjeta: se solapan y se duplicaría el gasto). Rango con solape, dos
   semanas para una descarga semanal.
2. Descargar de PayPal: Actividad → Descargar → informe de actividad, CSV.
3. Subirlos desde la bandeja, con el botón de subir fichero, que es lo
   cómodo. O por consola, que hace exactamente lo mismo porque comparten
   importador:

```bash
npm run importar uploads/extracto.xls
npm run importar uploads/paypal.csv
```

El del banco tiene que decir `saldosCuadran: true`. Ese campo comprueba que
el saldo de apertura más la suma de importes da el saldo final, y que el
saldo previo de cada apunte existe como saldo de otro. Si falla, falta o
sobra alguna fila.

Las dos comprobaciones localizan los extremos por la propia cadena de saldos,
no por la posición de las filas: el banco exporta unas veces de más reciente
a más antiguo y otras al contrario, y fiarse del orden hacía cantar
descuadres que no existían.

4. Abrir la bandeja y vaciar los pendientes. Al clasificar algo repetitivo,
   crear la regla: la próxima importación lo hará sola.
5. Si hay que **corregir** una regla, en `reglas.html` se le cambia la
   categoría en la propia tabla: la columna «Categoría» es un buscador, se
   escribe y se elige de la lista. Ojo con esto: *escribir* no guarda nada,
   solo cuenta elegir una opción.

   Y corregir la regla **no recategoriza lo ya importado**, porque las reglas
   se aplican al importar. Para eso está el botón **Reaplicar reglas** de esa
   misma página, que pasa las reglas otra vez por los movimientos que ya
   clasificó una regla.

   Lo que **no** toca, y por qué:

   | | |
   |---|---|
   | `clasif_origen = 'manual'` | lo decidiste tú; es lo que costaría recuperar |
   | `clasif_origen = 'importador'` | el parser supo por la *estructura* del fichero que era un traspaso de PayPal, y eso vale más que un texto que encaje por casualidad; colarlo en una categoría normal haría que un traspaso contase como gasto real |
   | `estado = 'ignorado'` | ya se descartó a propósito |

   El aviso da dos números: cuántos **cambian de categoría**, que es el que
   importa, y cuántos encajan con alguna regla, que es casi todo y por sí solo
   asusta sin significar nada.

   Lo que *no* hace: si una regla deja de encajar, el movimiento se queda con
   la categoría que ya tenía. Reaplicar nunca descategoriza; para eso está
   «devolver a la bandeja».

```bash
npm start        # http://localhost:3000
npm run dev      # se reinicia al guardar
```

## Comandos

| | |
|---|---|
| `npm start` | servidor |
| `npm run dev` | servidor con recarga |
| `npm run importar <fichero>` | importar |
| `npm run importar:seco <fichero>` | simular sin escribir |
| `npm run reclasificar` | reaplicar reglas a lo pendiente |
| `npm run reclasificar -- --todo` | reaplicarlas también a lo ya clasificado por regla |
| `npm run resumen` | estado por consola |
| `npm run db:estado` | conteos y comprobación de incoherencias |
| `npm run db:consola` | cliente mysql interactivo |
| `npm run db:seed` | reaplicar `db/seed.sql` |
| `npm run db:backup` | volcado con fecha |

**Todo lo que habla con la base entra en el contenedor.** Los `db:*` por
`bin/db.sh`, y `importar`, `importar:seco`, `reclasificar` y `resumen` con un
`docker compose exec -T app node bin/importar.js`. La base vive en el volumen
de Docker y el contenedor no publica el 3306, así que un `node` o un
`mysql -u presupuesto` lanzados desde el host no llegan: `src/db.js` cae a
`localhost:3306`, que es el MySQL del sistema, y solo da *access denied*.

`bin/db.sh` es además el único sitio del proyecto donde vive la invocación a
`mysqldump`: `copias.sh` tira de él.

Como el importador corre **dentro** del contenedor, el fichero que se le pasa
tiene que verse desde dentro, y lo único montado es `./uploads`. Por eso las
rutas son `uploads/algo.xls` y no una ruta cualquiera del host. Lo más cómodo
sigue siendo subirlos desde el navegador, que usa el mismo importador.

`npm start` y `npm run dev` son para el modo **sin Docker** (el `.env` lleva
comentadas las variables de ese modo). Con Docker el servidor ya es el
contenedor; para reiniciarlo, `docker compose restart app`.

Para que funcionen los que entran en el contenedor hay que **pertenecer al
grupo `docker`**, o darán *permission denied* en el socket:

```bash
sudo usermod -aG docker "$USER"   # y volver a entrar, para que el grupo cuente
```

## Despliegue en el VPS

Con Docker Compose. La app se ata a `127.0.0.1` en el host y quien la publica
es el **Caddy del host**, que pone el HTTPS y el filtro por IP: está en un
subdominio pero es **accesible solo desde WireGuard**. El bloque que hay que
pegar en el `Caddyfile` está en `caddy-presupuesto.txt`.

```bash
git clone git@github.com:barrerot/presupuesto.git
cd presupuesto
cp .env.example .env      # rellenar contraseñas, PUERTO_HOST y APP_UID/APP_GID
docker compose up -d --build
docker compose logs -f app
```

Los `.sql` de `db/` se ejecutan solos la primera vez que arranca el
contenedor de MySQL, con el volumen vacío.

Dos ajustes del `.env` que conviene no dejar al azar:

- `PUERTO_HOST`, el puerto del host al que se ata la app. Tiene que ser el
  mismo al que apunta el `reverse_proxy` del `Caddyfile`, o no se llega.
- `APP_UID` y `APP_GID`, el uid y gid con los que corre el contenedor. Tienen
  que ser los del dueño de `uploads/` en el host (`id -u`, `id -g`), porque el
  bind mount trae los permisos del host y tapa el `chown` de la imagen. Si no
  coinciden, subir un fichero desde el navegador falla con `EACCES`.

El `Dockerfile` hace `COPY . .`, así que un cambio de código no surte efecto
hasta un `docker compose up -d --build app`.

### Traer los datos de la máquina de desarrollo

Para no perder la clasificación ya hecha, en lugar de partir de cero:

```bash
# en local
mysqldump -u presupuesto -p --single-transaction --no-tablespaces presupuesto > volcado.sql
scp volcado.sql cuentas.buluu.es:~/

# en el VPS
docker compose exec -T db mysql -u presupuesto -p presupuesto < ~/volcado.sql
```

El volcado incluye `DROP TABLE IF EXISTS`, así que sobrescribe lo que creó la
inicialización sin conflictos.

### Seguridad

La app **no tiene autenticación**. Es deliberado: el control de acceso lo
hace la VPN. Por eso:

- El puerto 3000 **no se publica** en el host. Solo se llega por la red
  interna de Docker, es decir, a través de Caddy.
- Caddy responde 403 a todo lo que no venga de las redes de `REDES_VPN`.
- Si algún día se quita el filtro por IP, hay que poner `basic_auth` **antes**.

Averiguar la red que usa wg-easy:

```bash
docker exec wg-easy ip -4 addr show wg0 | grep inet
```

### Copias

```bash
crontab -e
# 15 4 * * *  cd /ruta/a/presupuesto && ./copias.sh >> copias/copias.log 2>&1
```

Guarda 30 días y avisa si el volcado sale sospechosamente pequeño. Conviene
sacar las copias fuera del VPS: lo que duele perder no son los movimientos
—se reimportan en un minuto— sino las 2.000 decisiones de clasificación.

El usuario del `crontab` tiene que estar en el grupo `docker`, igual que para
los `db:*`: `copias.sh` saca el volcado con `bin/db.sh`, que entra en el
contenedor. Comprobar que está puesto de verdad, que es fácil darlo por hecho:

```bash
crontab -l | grep copias.sh     # tiene que salir la línea
tail copias/copias.log          # y el log tiene que ir creciendo
```

## Descartado

- **Exportar a Google Sheets como respaldo.** Se implementó y se descartó en
  `d89b5f4`: el respaldo que importa son los `copias/*.sql.gz`, y una copia en
  Sheets no aportaba lo suficiente para mantener una cuenta de servicio de
  Google con su clave privada en el `.env`. El código no está en el historial,
  porque nunca se subió. Si algún día hace falta una copia *fuera* de este
  servidor, empezar por llevarse el `.sql.gz` a otra máquina, que es `scp` y no
  una API. (El mensaje de `d89b5f4` habla de una rama `sheets-aparcado`; se
  borró después, así que no la busques.)
