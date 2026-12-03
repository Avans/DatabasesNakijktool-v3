# Nakijktool v3

SQL-nakijktool voor Brightspace, zonder Docker en zonder eigen server.

- **Vercel** (gratis Hobby-plan) serveert de API en het Brightspace-component. Slaapt nooit.
- **TiDB Cloud Starter** (gratis) draait de `databaas`-administratie en de zeven
  oefendatabases. TiDB spreekt het MySQL-protocol en het MySQL-dialect.
- **Twee cronjobs per dag** controleren of database en studentaccount het nog doen.

Studenten blijven gewoon MySQL schrijven: dubbele quotes zijn tekst, `||` is OR,
tekstvergelijkingen zijn hoofdletterongevoelig en de foutmeldingen zijn die van
MySQL. Op een paar punten gedraagt TiDB zich anders dan MySQL; die zijn in de code
opgevangen en staan in [Verschillen met MySQL](#verschillen-met-mysql).

> v3 draaide eerst op Aiven for MySQL. Dat gratis plan is vervallen, en sinds
> december 2026 draait de tool op TiDB Cloud.

## Wat er verandert ten opzichte van v2

| | v2 | v3 |
|---|---|---|
| Hosting | Docker op eigen host | Vercel serverless (regio Frankfurt) |
| Database | MySQL 5.7 in Docker | TiDB Cloud Starter (MySQL-compatibel), Frankfurt |
| Nakijken | asynchroon, frontend polt | direct in de POST, uitslag meteen terug |
| Studentquery's | zelfde pool als administratie | apart account, read-only transactie, 5s limiet |
| Volgorde van rijen | telt altijd mee | telt alleen mee als het modelantwoord `ORDER BY` heeft |
| Inzendingen | 54 MB historie | lege tabel bij een schone installatie (historie blijft in `sqlinit/`) |

De URL-vorm blijft identiek (`/assignments/:id`), dus in Brightspace verandert
alleen de hostnaam.

---

# Installatie

Eenmalig, ongeveer 30 minuten. Je hebt nodig: een TiDB Cloud-account, een
Vercel-account, Node 18 of nieuwer, en de `mysql`-client op je laptop.

Er zijn twee manieren om de database te vullen (stap 4): vanuit de originele
SQL-dumps van het v2-project, of vanuit een dump van een bestaande installatie
(bijvoorbeeld een backup). Voor de eerste zet je de twee checkouts naast elkaar,
dan vindt het laadscript ze vanzelf:

```
Repos/
├── DatabasesNakijktool-v2/sqlinit/     de dumps
└── DatabasesNakijktool-v3/             dit project
```

```bash
# mysql-client installeren
brew install mysql-client          # macOS
sudo apt install mysql-client      # Ubuntu
```

Op macOS is `mysql-client` keg-only: Homebrew zet hem niet in je PATH. Zonder deze
stap krijg je `the 'mysql' client is not installed or not on PATH.` Voeg hem toe:

```bash
echo 'export PATH="/opt/homebrew/opt/mysql-client/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
mysql --version    # ter controle
```

(Op een Intel-Mac is het pad `/usr/local/opt/mysql-client/bin`.)

Installeer daarna de npm-pakketten; de controlescripts en de tests hebben ze nodig:

```bash
npm install
```

## Stap 1 — TiDB-cluster aanmaken

1. Ga naar [tidbcloud.com](https://tidbcloud.com) → **Create Cluster** → **Starter**.
2. Kies als regio **Frankfurt (eu-central-1)**. Vercel draait de functies ook in
   Frankfurt (`regions` in `vercel.json`); een andere regio maakt elke inzending
   merkbaar trager.
3. Open het cluster → **Connect** → **Generate Password**.

Noteer uit het Connect-venster: `HOST`, `PORT` (4000) en `USERNAME`. De
gebruikersnaam begint met een voorvoegsel dat bij je cluster hoort, bijvoorbeeld
`3xQs1Bu5VKDDVNE.root`. Elke gebruiker op dit cluster moet dat voorvoegsel hebben,
ook het studentaccount uit stap 5.

Een CA-certificaat downloaden hoeft niet: TiDB Cloud gebruikt een publiek vertrouwd
certificaat, en zowel de API als de scripts controleren dat tegen de standaard-CA's
van het systeem.

Het Connect-venster noemt ook een database (bijvoorbeeld `test` of een eigen naam).
Die gebruikt de tool niet; het laadscript maakt zelf `databaas` en de oefendatabases aan.

## Stap 2 — Databases aanmaken

Dit doet het laadscript uit stap 4 zelf. Weigert het cluster dat, dan noemt het
script welke databases ontbreken. Je maakt ze dan aan in de SQL-editor van TiDB Cloud:

```
databaas  fun4all  muziekscholen  outerspace
studentactiviteiten  muziekstukken  ruimtereis  employees
```

## Stap 3 — Lokale configuratie

```bash
cp .env.example .env
```

Vul `.env` met de gegevens uit stap 1:

```ini
DB_HOST=gateway01.eu-central-1.prod.aws.tidbcloud.com
DB_PORT=4000
DB_USER=3xQs1Bu5VKDDVNE.root
DB_PASSWORD=<wachtwoord uit het Connect-venster>
DB_NAME=databaas
```

Verzin verder twee lange willekeurige waarden:

```bash
openssl rand -hex 32   # voor SECRET_KEY
openssl rand -hex 32   # voor CRON_SECRET
```

## Stap 4 — Database vullen

**Vanuit de v2-dumps** (schone installatie, lege `submissions`):

```bash
./scripts/load-database.sh
```

Dit laadt de dumps uit de `sqlinit/`-map van het v2-project in de juiste volgorde,
maakt een **lege** `submissions`-tabel aan en corrigeert enkele modelantwoorden.
Duurt een paar minuten, vooral door de 459 opdrachten.

Het script zoekt `sqlinit/` op deze plekken, in deze volgorde: `$SQLINIT_DIR`,
`./sqlinit`, de bovenliggende map, en een broer-checkout
`DatabasesNakijktool-v2/sqlinit`. Staat het v2-project ergens anders, zet dan het
pad in `.env`:

```ini
SQLINIT_DIR=/pad/naar/DatabasesNakijktool-v2/sqlinit
```

Aan het eind zie je een telling; die hoort er zo uit te zien:

```
  assignments: 459
  regexes:     634
  connections: 7
  submissions: 0
```

**Vanuit een dump van een bestaande installatie** (inclusief inzendingen):

```bash
./scripts/import-dump.sh backup.sql
```

Hoe je zo'n dump maakt staat bij [Backup maken](#backup-maken).

Beide scripts halen de dump door `scripts/tidb-compat.sed`. Dat haalt
`DEFINER`-clausules en `LOCK TABLES` weg, en zet de `latin1`- en `utf8`-tabellen om
naar `utf8mb4_general_ci` — zie [Verschillen met MySQL](#verschillen-met-mysql).

## Stap 5 — Beperkt account voor studentquery's

Query's van studenten draaien onder een apart account dat alleen mag lezen in de
oefendatabases, en niets mag in `databaas`.

1. Zet in `.env` de naam, mét het voorvoegsel uit stap 1:
   `STUDENT_DB_USER=3xQs1Bu5VKDDVNE.nakijk_student`
2. Verzin een wachtwoord en zet het in `.env` bij `STUDENT_DB_PASSWORD`.
3. Laden:

```bash
./scripts/run-sql.sh sql/02-student-user.sql
```

Naam en wachtwoord staan niet in het SQL-bestand: daar staan `${STUDENT_DB_USER}`
en `${STUDENT_DB_PASSWORD}`, en `run-sql.sh` vult die bij het draaien in vanuit
`.env`. Zo komt het geheim nooit in git terecht. Wijzig je later het wachtwoord in
`.env`, draai dit bestand dan opnieuw — de `ALTER USER`-regel zet het wachtwoord
dan gelijk.

Controleren of het slot dicht zit (vul het studentwachtwoord in als erom gevraagd wordt):

```bash
# moet een aantal teruggeven
mysql -h $DB_HOST -P 4000 -u "$STUDENT_DB_USER" -p \
  --ssl-mode=VERIFY_IDENTITY --ssl-ca=/etc/ssl/cert.pem \
  -e "SELECT COUNT(*) FROM fun4all.student"

# moet 'command denied' geven
mysql -h $DB_HOST -P 4000 -u "$STUDENT_DB_USER" -p \
  --ssl-mode=VERIFY_IDENTITY --ssl-ca=/etc/ssl/cert.pem \
  -e "SELECT COUNT(*) FROM databaas.assignments"
```

(`/etc/ssl/cert.pem` is de CA-bundel van macOS; op Ubuntu is het
`/etc/ssl/certs/ca-certificates.crt`.)

> Dit is een extra slot, geen enige slot: elke studentquery draait sowieso in een
> read-only transactie met een tijdslimiet, en alleen `SELECT`/`WITH` komt er langs.

## Stap 6 — Referentiequery's controleren

```bash
npm run verify-assignments
```

Draait alle 459 modelantwoorden echt uit tegen de oefendatabases. Faalt er één, dan
kan geen student die opdracht goed krijgen — dus dit is de belangrijkste controle na
het laden. "returns 0 rows" is niet altijd fout; sommige opdrachten horen leeg te zijn.

Bij een schone installatie hoort hier `All reference queries run successfully` te
staan. Het script eindigt met exitcode 1 als er iets faalt, dus het is ook bruikbaar
in een CI-stap.

### Verschillen met MySQL

TiDB is MySQL-compatibel, maar geen MySQL. Deze verschillen raken de nakijktool;
ze zijn allemaal opgevangen. Dit staat hier zodat je de symptomen herkent.

**Volgorde van rijen.** MySQL geeft rijen zonder `ORDER BY` in de praktijk terug in
de volgorde van de primaire sleutel. TiDB is gedistribueerd en doet dat niet; een
`GROUP BY` kwam zelfs bij elke uitvoering in een andere volgorde terug. Omdat de
tool rij voor rij vergelijkt, zou een student die precies het modelantwoord
inlevert dan willekeurig fout gerekend worden. Twee maatregelen:

- `lib/db.js` draait studentquery's op één worker (`tidb_executor_concurrency = 1`),
  zodat dezelfde query steeds dezelfde volgorde geeft.
- Heeft het modelantwoord geen `ORDER BY` (buiten subquery's), dan vergelijkt
  `lib/models/Assignment.js` de rijen ongeacht hun volgorde. Mét `ORDER BY` telt de
  volgorde gewoon mee. Een student die een overbodige `ORDER BY` toevoegt, wordt
  dus niet meer afgekeurd.

Gevolg: de verwachte uitvoer die studenten zien (`resultsHTML`, ooit op MySQL
gemaakt) kan bij opdrachten zonder `ORDER BY` in een andere volgorde staan dan wat
hun eigen query teruggeeft. Dat is geen fout.

**Read-only transactie.** TiDB weigert `START TRANSACTION READ ONLY`, en met
`tidb_enable_noop_functions` aan accepteert hij het zonder iets te blokkeren.
Studentquery's draaien daarom in een *stale read*-transactie
(`START TRANSACTION READ ONLY AS OF TIMESTAMP NOW() - INTERVAL 1 SECOND`). Daarin
weigert TiDB echt elke schrijfactie. Dat is nodig, want TiDB voert
`WITH x AS (...) DELETE ...` gewoon uit, en dat begint met `WITH`, dus de
`SELECT`/`WITH`-controle laat het door. Bijwerking: studentquery's op
`information_schema` geven `invalid transaction`. Geen opdracht gebruikt dat.

**Collatie.** De oefentabellen waren `latin1` (`latin1_swedish_ci`) of `utf8`,
allebei hoofdletterongevoelig: `WHERE oplcode = 'in'` vindt ook `IN`. TiDB kent
voor `latin1` alleen het hoofdlettergevoelige `latin1_bin`. `tidb-compat.sed` zet
die tabellen daarom bij het laden om naar `utf8mb4_general_ci`.

**Tabelnamen** zijn in TiDB hoofdletterongevoelig (`lower_case_table_names=2`),
net als op de v2-server. `SELECT * FROM Componist` werkt dus weer. De correcties
in `sql/03-assignment-query-fixes.sql` stammen uit de Aiven-tijd en blijven staan;
ze werken op elke server.

**`sql_mode`.** `lib/db.js` zet bij elke studentquery de MySQL-standaardmodus, zodat
studenten schrijven wat ze gewend zijn, wat de server ook als standaard heeft. Wil
je een andere modus, zet dan `STUDENT_SQL_MODE` in `.env`.

**Geen stored procedures of functies.** TiDB ondersteunt ze niet. De tool gebruikt
ze niet; de view `resultaten_view` werkt wel.

## Stap 7 — Naar Vercel

De Vercel-CLI zit als devDependency in dit project, dus `npx` volstaat:

```bash
npx vercel login
npx vercel link               # bestaand project kiezen, of een nieuw aanmaken
```

Zet de omgevingsvariabelen:

```bash
# alle waarden uit .env, één voor één
npx vercel env add DB_HOST production
npx vercel env add DB_PORT production
npx vercel env add DB_USER production
npx vercel env add DB_PASSWORD production
npx vercel env add DB_NAME production
npx vercel env add STUDENT_DB_USER production
npx vercel env add STUDENT_DB_PASSWORD production
npx vercel env add SECRET_KEY production
npx vercel env add CRON_SECRET production
npx vercel env add CORS_ORIGIN production
```

`DB_SSL_CA` en `SQLINIT_DIR` hoeven niet mee. Staat er nog een `DB_SSL_CA` van een
eerdere server, verwijder die dan (`npx vercel env rm DB_SSL_CA production`): een
verkeerd CA-certificaat laat de TLS-controle mislukken.

> `vercel.json` schrijft `/assignments/...` om naar één functie
> (`api/assignments.js`) en geeft het staartstuk mee als `?path=`. Een bestandsnaam
> als `api/assignments/[...path].js` leek hetzelfde te doen, maar matchte op de
> deploy maar één segment: `/assignments/:id` werkte, `/assignments/:id/submissions`
> gaf een 404 van Vercel zelf en bereikte de functie nooit.

Controleer daarna wat er staat:

```bash
npx vercel env ls production
```

Deployen:

```bash
npx vercel --prod
```

Je krijgt een URL terug, bijvoorbeeld `https://db-nakijk.vercel.app`.

> Omgevingsvariabelen worden ingebakken bij de deploy. Voeg je er later een toe,
> deploy dan opnieuw — anders ziet de draaiende versie hem niet.

> De cronjobs uit `vercel.json` (11:59 en 23:59 UTC) worden pas actief na een
> **productie**-deploy. Controleer ze in het Vercel-dashboard onder **Settings → Cron Jobs**.

## Stap 8 — Testen

### Lokaal, zonder Vercel-account

`vercel dev` wil eerst een `vercel login` en een gekoppeld project. Om de API tegen
de echte database te draaien zonder dat, is er een kleine eigen server
(`scripts/dev-server.js`) die dezelfde handlers uit `api/` laadt en de rewrites uit
`vercel.json` toepast:

```bash
npm run dev:local                  # http://localhost:3000
```

De smoke-test werkt tegen elke basis-URL, dus ook tegen die server:

```bash
./scripts/smoke-test.sh http://localhost:3000 20105
```

Losse endpoints met de hand:

```bash
curl http://localhost:3000/api/health
curl http://localhost:3000/assignments/20105
curl -X POST http://localhost:3000/assignments/116/submissions \
  -H 'Content-Type: application/json' \
  -d '{"email":"test@example.com","query":"SELECT * FROM activiteit WHERE actcode = \"KLS\""}'
```

### Met `vercel dev`

Wil je het echte Vercel-gedrag (inclusief de `crons`-configuratie):

```bash
npx vercel login
npx vercel link
npm run dev
```

### Tegen de deploy

```bash
./scripts/smoke-test.sh https://db-nakijk.vercel.app 20105
```

Vervang `20105` door een bestaand opdrachtnummer. Het script controleert de
health-check, het ophalen van een opdracht, het inleveren van een fout antwoord,
het blokkeren van `DROP TABLE`, CORS en het serveren van het component.

Ruim daarna de testinzendingen op:

```bash
./scripts/run-sql.sh -e "DELETE FROM submissions WHERE userName='smoke-test-user'"
```

## Stap 9 — Brightspace aanpassen

In je Brightspace-pagina's verandert alleen de `src` van het script:

```html
<script src="https://db-nakijk.vercel.app/datab1-component.js"></script>

<wd-datab1 aid="20105"></wd-datab1>
```

Het component leidt de API-URL af van waar het script vandaan komt, dus je hoeft
verder niets te configureren. Wil je het toch ergens anders vandaan laden:

```html
<script>window.NAKIJK_API_URL = 'https://db-nakijk.vercel.app';</script>
<script src="https://db-nakijk.vercel.app/datab1-component.js"></script>
```

Zet daarna `CORS_ORIGIN` in Vercel op je Brightspace-domein in plaats van `*`.

---

# Problemen oplossen

| Melding | Oorzaak | Oplossing |
|---|---|---|
| `the 'mysql' client is not installed or not on PATH` | Homebrew houdt `mysql-client` keg-only | PATH-regel uit [Installatie](#installatie) |
| `could not find the v2 sqlinit/ directory` | v2-checkout staat ergens anders | `SQLINIT_DIR` in `.env` |
| `CREATE DATABASE was refused` | cluster laat het niet toe via SQL | databases aanmaken in de SQL-editor (stap 2) |
| `Missing database configuration: DB_PORT` | variabele niet gezet in Vercel | `npx vercel env add DB_PORT production`, dan opnieuw deployen |
| `SSL connection error: certificate verify failed` | een oud `DB_SSL_CA` (bijv. van Aiven) staat nog in `.env` of Vercel | `DB_SSL_CA` leegmaken of verwijderen |
| `Access denied for user` | gebruikersnaam zonder het voorvoegsel van het cluster | `DB_USER`/`STUDENT_DB_USER` met voorvoegsel (stap 1) |
| `{"error":"Invalid assignment id"}` | opdrachtnummer kwam niet aan bij de functie | opgelost via de rewrite in `vercel.json`; opnieuw deployen |
| `{"database":"unreachable","error":"ECONNREFUSED"}` | omgevingsvariabelen niet gezet, of pas na de laatste deploy | zetten in Vercel en **opnieuw deployen** |
| `NOT_FOUND` op `POST /assignments/:id/submissions` | route met meerdere segmenten kwam niet bij de functie | opgelost via de rewrite in `vercel.json`; opnieuw deployen |
| `only support read-only statement during read-only staleness transactions` | student probeerde te schrijven (bijv. `WITH ... DELETE`) | zo hoort het |
| `maximum statement execution time exceeded` | studentquery liep langer dan `STUDENT_QUERY_TIMEOUT_MS` | zo hoort het |
| Alles traag, of verbindingen geweigerd | gratis maandquotum van het cluster op | verbruik bekijken in TiDB Cloud; reset aan het begin van de maand |

Een deploy nakijken zonder browser:

```bash
curl https://db-nakijk.vercel.app/api/health
npx vercel logs <deployment-url>
```

`/api/health` geeft `200` met `"database":"reachable"` als alles klopt, en anders
`503` met de reden erbij.

---

# Onderhoud

## Blijft de database wel aan staan?

Een TiDB Cloud Starter-cluster schaalt naar nul als er niets gebeurt en wordt bij
de volgende verbinding vanzelf wakker. De eerste query daarna duurt een of twee
seconden langer; `lib/db.js` probeert een mislukte verbinding één keer opnieuw.

Het gratis plan heeft een maandquotum voor opslag en rekenwerk ("Request Units").
Deze tool gebruikt daar maar een fractie van, maar raakt het op, dan wordt het
cluster tot het begin van de volgende maand afgeknepen. Het verbruik staat in de
TiDB Cloud-console bij het cluster. Zie de
[limieten van TiDB Cloud Starter](https://docs.pingcap.com/tidbcloud/serverless-limitations/)
voor de actuele cijfers.

`api/cron/keepalive.js` draait twee keer per dag echte query's: op `databaas`, en
met het studentaccount op een oefendatabase. Dat is niet nodig om het cluster aan
te houden, maar een verkeerd wachtwoord of een kapotte deploy zie je zo terug als
mislukte run in het cron-log, ook in vakanties.

Handmatig:

```bash
curl -H "Authorization: Bearer $CRON_SECRET" https://db-nakijk.vercel.app/api/cron/keepalive
```

Zonder de juiste `Authorization`-header antwoordt het endpoint met `401`.

### Zet er een externe monitor naast

Twee cronjobs per dag zijn dun. Op het Hobby-plan mag elke cronjob hooguit één
keer per dag draaien, en een mislukte run stuurt geen mail. Zet daarom gratis een
monitor bij [UptimeRobot](https://uptimerobot.com) op:

```
https://db-nakijk.vercel.app/api/health
```

Dat endpoint doet een echte `SELECT` op de database, en je krijgt meteen een mail
als de API eruit ligt.

## Backup maken

Een volledige dump, inclusief inzendingen, met de gegevens uit `.env`:

```bash
set -a; source .env; set +a
MYSQL_PWD="$DB_PASSWORD" mysqldump -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" \
  --ssl-mode=VERIFY_IDENTITY --ssl-ca=/etc/ssl/cert.pem \
  --single-transaction --set-gtid-purged=OFF --no-tablespaces \
  --databases databaas fun4all muziekscholen outerspace \
              studentactiviteiten muziekstukken ruimtereis employees \
  > backup-$(date +%F).sql
```

Terugzetten, ook op een nieuw cluster: `./scripts/import-dump.sh backup-<datum>.sql`.
Maak daarna het studentaccount opnieuw aan (stap 5); accounts zitten niet in de dump.

## Handige commando's

```bash
npm install                               # eenmalig, en na het wisselen van branch
npm test                                  # nakijk-regels testen (geen database nodig)
npm run dev:local                         # API lokaal draaien, zonder Vercel-account
npm run load-database                     # oefendatabases (her)laden uit de v2-dumps
./scripts/import-dump.sh backup.sql       # volledige dump terugzetten
npm run verify-assignments                # modelantwoorden controleren
./scripts/run-sql.sh -e "SELECT ..."      # los SQL-statement
./scripts/run-sql.sh bestand.sql          # SQL-bestand, met ${VAR} uit .env
npx vercel logs <deployment-url>          # logs bekijken
```

## Inzendingen bekijken

De view `resultaten_view` uit v2 bestaat nog:

```bash
./scripts/run-sql.sh -e "SELECT * FROM resultaten_view LIMIT 20"
```

Resultaten per student:

```bash
./scripts/run-sql.sh -e "
  SELECT userName, COUNT(*) AS ingeleverd,
         SUM(statusID IN (1,5)) AS goed
  FROM submissions GROUP BY userName ORDER BY goed DESC"
```

## Nieuw studiejaar

```bash
./scripts/run-sql.sh -e "TRUNCATE TABLE submissions"
```

## Oefendatabases herstellen

Heeft er iets de oefendata aangepast, dan zet `./scripts/load-database.sh` alles
terug naar de oorspronkelijke staat. Let op: dat leegt ook `submissions` — maak
eerst een [backup](#backup-maken) als je de inzendingen wilt houden.

Het script is idempotent — je kunt het zo vaak draaien als je wilt. Draai daarna
`npm run verify-assignments` om te bevestigen dat alle 459 modelantwoorden het nog
doen.

## Een opdracht aanpassen

De opdrachten staan in `databaas.assignments`, geladen uit de v2-dumps. Een
`UPDATE` met de hand verdwijnt bij de volgende `load-database.sh`. Zet correcties
daarom in `sql/03-assignment-query-fixes.sql`; dat bestand draait automatisch mee
aan het eind van het laden.

---

# Structuur

```
DatabasesNakijktool-v3/
├── api/
│   ├── assignments.js             alle drie de endpoints
│   ├── cron/keepalive.js          dagelijkse end-to-end-check van de database
│   └── health.js                  statuscheck
├── lib/
│   ├── db.js                      connectiepools, retry, sandbox voor studentquery's
│   ├── cors.js
│   ├── models/                    Assignment (incl. resultaatvergelijking), Submission, ...
│   └── services/                  nakijklogica, tokens
├── public/datab1-component.js     component voor Brightspace
├── scripts/
│   ├── load-database.sh           v2-dumps laden en corrigeren
│   ├── import-dump.sh             volledige dump (backup) laden
│   ├── tidb-compat.sed            maakt MySQL-dumps geschikt voor TiDB
│   ├── ssl-args.sh                TLS-opties voor de mysql-client
│   ├── run-sql.sh                 los statement of bestand, vult ${VAR} uit .env
│   ├── dev-server.js              API lokaal draaien zonder Vercel
│   ├── smoke-test.sh              end-to-end check tegen een basis-URL
│   ├── verify-assignments.js      alle 459 modelantwoorden uitvoeren
│   └── load-env.js                .env inlezen zonder extra dependency
├── sql/
│   ├── 01-submissions-schema.sql  lege submissions-tabel
│   ├── 02-student-user.sql        beperkt account (naam en wachtwoord uit .env)
│   └── 03-assignment-query-fixes.sql  correcties op de v2-modelantwoorden
├── test/verification.test.js      nakijkregels, zonder database
├── vercel.json                    routes, regio, cronjobs
└── .env.example
```

## API

| Methode | Pad | Doel |
|---|---|---|
| GET | `/assignments/:id` | opdracht met omschrijving en verwachte uitvoer |
| GET | `/assignments/:id/submissions/:userId` | inzending van een student (204 als er nog niets is) |
| POST | `/assignments/:id/submissions` | inleveren; antwoord bevat meteen de uitslag |
| GET | `/api/health` | statuscheck |
| GET | `/api/cron/keepalive` | dagelijkse check; vereist `Authorization: Bearer $CRON_SECRET` |

Statuscodes in `statusId`: `0` in behandeling, `1` goedgekeurd, `2` afgewezen
(commentaar of geen `SELECT`), `3` fout resultaat, `4` verplichte constructie mist,
`5` handmatig goedgekeurd.

## Omgevingsvariabelen

| Variabele | Nodig in Vercel | Betekenis |
|---|---|---|
| `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME` | ja | TiDB-connectie; ontbreekt er één, dan zegt de API dat met naam en al |
| `DB_SSL_CA` | nee | alleen voor een server met een eigen CA; leeg = systeem-CA's |
| `STUDENT_DB_USER`, `STUDENT_DB_PASSWORD` | ja | beperkt account (met voorvoegsel); leeg = terugvallen op `DB_USER` |
| `STUDENT_QUERY_TIMEOUT_MS` | optioneel | tijdslimiet per studentquery (standaard 5000) |
| `STUDENT_SQL_MODE` | optioneel | `sql_mode` voor studentquery's; standaard de MySQL-standaardmodus |
| `DB_CONNECTION_LIMIT` | optioneel | connecties per pool (standaard 3) |
| `CORS_ORIGIN` | ja | toegestane origins, komma-gescheiden of `*` |
| `SECRET_KEY` | ja | ondertekent het token bij een goedgekeurde inzending |
| `CRON_SECRET` | ja | beschermt `/api/cron/keepalive` |
| `SQLINIT_DIR` | nee | alleen lokaal: waar de v2-dumps staan |
