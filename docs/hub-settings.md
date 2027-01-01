# Every setting of the hub, in one list

A hub takes two kinds of settings. What a manager sets in the app (the location's settings, the printers, the
staff, the keys) is kept in the hub's database and is in `docs/location-settings.md`, `docs/hub-keys.md` and
each feature's own page. This page is the other kind: the **names in the surroundings of the hub's programs**,
`POS_SECRET` and its like, which on a hub come out of `/opt/pos/.env`.

**This page is written by a test and held by it** (`backend/tests/hub/test_settings_list.py`). What a setting
says is a line kept by hand there; every other column is read out of the code, the compose file, `hubctl`,
`bootstrap.sh` and `env.example`. A name the backend starts to read, or stops reading, fails the test until
the list follows. After a change:

    cd backend && POS_SETTINGS_WRITE=1 .venv/bin/python -m pytest tests/hub/test_settings_list.py

## How a setting reaches a hub's programs

A line in `/opt/pos/.env` reaches a program only when `infra/hub/docker-compose.yml` hands it on: Docker
Compose gives a container the names its service lists and no other, and the compose file names no
`env_file`. That is what the third column says of each name:

- **From `/opt/pos/.env`, to `api`**: the compose file hands the line to that service. Where the file says
  nothing the service gets nothing, or the value named, and the backend goes by what "What it says" gives
  as "unless set".
- **Set by the compose file**: the service gets the value the compose file has, whatever the hub's file says.
- **Taken by the compose file itself**, or **read by `hubctl`**: the line is no program's setting; it
  changes how the services are run or what a `hubctl` command does.
- **Not from the hub's file**: the backend reads the name and no service is handed it, so a line in
  `/opt/pos/.env` changes nothing. It is for a laptop and the tests, or says where the image has put
  something. They are listed again at the end.

A changed line is in force after `sudo hubctl update`, which starts the services again as the file now has
them. A key that can be typed in the app is, once typed there, the one in force over the line here
(`docs/hub-keys.md`).

## The hub itself

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POSTGRES_PASSWORD` | The database's password. The compose file puts it into `DATABASE_URL`. | From `/opt/pos/.env`, to `db`; the hub does not start without it. | `bootstrap.sh`; shown in `env.example` | PostgreSQL |
| `DATABASE_URL` | Where the hub's PostgreSQL is. Without it the backend keeps everything in memory, as a laptop and the tests do. | Set by the compose file for `api`: `postgresql://pos:${POSTGRES_PASSWORD}@db:5432/pos`. | Nobody on a hub | 30 modules of the backend |
| `POS_NODE` | The hub's name (`pos-hub1`): what `/health` and the screens' feed call it, and a name on its certificate. | From `/opt/pos/.env`, to `api`; `hub` when the file does not say. | `bootstrap.sh`; shown in `env.example` | `pos.api.system`, `pos.tls`, `hubctl` |
| `POS_MACHINE_DIR` | The folder the hub's watch leaves its note in: how full the disk is, how old the last backup is, when the hub was started again. Without it nobody is told of the machine. | Set by the compose file for `api`: `/machine`. | Nobody on a hub | `pos.api.machine` |
| `POS_SECRET` | 256 random bits, the same on every hub of a location: sign-in tokens are signed with it, the keys typed in the app are sealed with it, and the location's certificate authority is made from it. Without it a hub makes a secret of its own (`POS_KEYS_FILE`). | From `/opt/pos/.env`, to `api`. | `bootstrap.sh`; shown in `env.example` | `pos.keys` |
| `POS_KEYS_FILE` | The file a hub keeps its own secret in when it has no `POS_SECRET` (`/keys/vault.key`, on the `pos-keys` volume). | **Not from the hub's file.** | Nobody on a hub | `pos.api.auth`, `pos.keys` |
| `POS_TIMEZONE` | The restaurant's time zone: the day that order numbers, reports and the time clock count through. The hub's own machine is put on it, where it was left on UTC. | From `/opt/pos/.env`, to `api`; `America/New_York` when the file does not say. | By hand; shown in `env.example` | `pos.localtime`, `hubctl` |
| `POS_LOCATION` | What the restaurant is called in a text to a customer. A hub without it names no restaurant there. | From `/opt/pos/.env`, to `api`. | By hand | `pos.api.app` |
| `POS_DB_POOL` | The most connections the hub's one pool opens to the database (16 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.db` |
| `POS_API_MEMORY` | The most memory the API's container may take. | From `/opt/pos/.env`, taken by the compose file itself. | By hand; shown in `env.example` | the compose file |
| `POS_DB_MEMORY` | The most memory the database's container may take. | From `/opt/pos/.env`, taken by the compose file itself. | By hand; shown in `env.example` | the compose file |
| `POS_BACKUPS_KEEP` | How many backups `hubctl backup` leaves in `/var/backups/pos` (14 unless set). | From `/opt/pos/.env`, read by `hubctl`. | By hand; shown in `env.example` | `hubctl` |
| `COMPOSE_PROFILES` | Which of the optional services Docker Compose runs: `pbx` for the tunnel to the PBX, `oldpos` for the cable from the old DOS POS. Docker Compose reads it from the hub's file by itself. | From `/opt/pos/.env`, read by Docker Compose and `hubctl`. | `hubctl`; shown in `env.example` | Docker Compose, `hubctl` |

## Who may call the hub

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_API_FROM` | The networks the firewall lets reach the API's ports (`172.19.1.0/24,10.27.1.0/24`); `hubctl firewall on` writes it and puts it in force. | From `/opt/pos/.env`, read by `hubctl`. | `hubctl`; shown in `env.example` | `hubctl` |
| `POS_ALLOWED_ORIGINS` | The websites a browser may let call the hub, comma-separated (`https://tools.example`). Empty on a restaurant's hub: the apps are not web pages and need none. | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.api.app` |
| `POS_UNSIGNED_SCREENS` | `1` for the days of a change-over: screens with an app older than the sign-in token act as they did. It holds for seven days from the first start that saw it. | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.api.auth`, `hubctl` |
| `POS_TLS_NAMES` | The names and addresses the hub's https certificate is for. `hubctl` works them out from the hub's name, its addresses and `POS_TLS_ALSO`. | From `/opt/pos/.env`, to `api`. | `hubctl` | `pos.tls`, `hubctl` |
| `POS_TLS_ALSO` | More names or addresses for the certificate than the hub has by itself, comma-separated; `sudo hubctl tls names` after a change. | From `/opt/pos/.env`, read by `hubctl`. | By hand | `hubctl` |
| `POS_TLS_DIR` | The folder the hub keeps its certificate and key in (`/keys/tls`). | **Not from the hub's file.** | Nobody on a hub | `pos.tls` |

## Staff and sign-in

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_STAFF` | The staff as the hub's file names them (`o1:Owner:owner:0000`, comma-separated), read until the staff are changed in the app. `bootstrap.sh` writes the owner. | From `/opt/pos/.env`, to `api`. | `bootstrap.sh`; shown in `env.example` | `pos.api.app`, `pos.identity.staff`, `pos.identity.staffctl` |
| `POS_STAFF_WATCH_SECONDS` | How often the hub looks whether the stored staff are still the ones it has in force, and puts them in force when not: a change made on the location's other hub (60 seconds unless set, never under half a second). | From `/opt/pos/.env`, to `api`. | By hand | `pos.api.staff` |
| `POS_DEMO` | `1` on a bench or a show hub only: the demo staff's PINs from the guide sign in. | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.identity.staff` |
| `POS_PHOTOS_DIR` | The folder the event photos are files in. Without it they are kept in memory. | Set by the compose file for `api`: `/photos`. | Nobody on a hub | `pos.identity.photos` |
| `POS_PHOTOS_DAYS` | How many days an event photo is kept (30 unless set, 90 at the most). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.identity.photos` |
| `POS_PHOTOS_KEEP` | How many event photos are kept (100000 unless set, 10000000 at the most). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.identity.photos` |
| `POS_FACE_MODELS` | The folder the face models are in (`/app/models`, where the image has them). | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |
| `POS_FACE_DETECTOR` | The model file that finds a face in a frame (`det_500m.onnx`). | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |
| `POS_FACE_RECOGNIZER` | The model file that turns a face into its 512 numbers (`w600k_r50.onnx`). | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |
| `POS_FACE_THRESHOLD` | How alike a frame and a person's enrolled views must be to be theirs (0.45). | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |
| `POS_FACE_STRONG` | How alike they must be to sign in on one frame (0.60). Below it, two frames in a row must agree. | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |
| `POS_FACE_VERIFY` | The fewest seconds between two recognisings of the face of whoever is signed in (3.0). | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |
| `POS_FACE_THREADS` | How many threads the recognising may take (four, or as many as the hub has cores). | **Not from the hub's file.** | Nobody on a hub | `pos.identity.faces` |

## The menu, the floor and the prices

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_MENU` | The menu an empty database is seeded from: `gloriafood` (the default), `restaurant`, `example`, or the path of an export or a workbook. From then on the database is the menu. | **Not from the hub's file.** | Nobody on a hub | `pos.menu.seed`, `pos.menu.service` |
| `POS_FLOOR` | A JSON file with the floor plan the hub starts with (the bundled `floor/data/floor.json` otherwise). A plan drawn in the floor editor stands in for it. | **Not from the hub's file.** | Nobody on a hub | `pos.floor.plan` |
| `POS_TAX_PROFILE` | A JSON file with the location's tax profile. Without one: Massachusetts with Winchester's local option. | **Not from the hub's file.** | Nobody on a hub | `pos.tax.model` |
| `POS_PRICING` | A JSON file with the rules for discounts, comps and service charges. Without one: this restaurant's own. | **Not from the hub's file.** | Nobody on a hub | `pos.orders.adjustments` |

## Printing

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_PRINTERS` | The printers, as `name=host[:port][/dialect]`, comma-separated. A start only: once printers are saved in the app, the saved ones are the printers. `hubctl printers` writes it. | From `/opt/pos/.env`, to `api`. | `hubctl` | `pos.printing.service` |
| `POS_PRINT_DIRECT` | `0` keeps a backend from writing to the printers itself and leaves each job for a screen to carry, which is for a backend that cannot reach the restaurant's printers. A hub prints itself. | Set by the compose file for `api`: `1`. | Nobody on a hub | `pos.api.app`, `pos.printing.service` |
| `POS_CJK_FONT` | A font file with Chinese in it, for tickets printed as a picture. Without it the first font the machine has out of a short list. | **Not from the hub's file.** | Nobody on a hub | `pos.printing.escpos` |

## Phones

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_PBX_SSH` | `user@host` of the PBX, for the SSH tunnel that brings its manager interface to the hub. `hubctl pbx link` writes it. | From `/opt/pos/.env`, to `pbx`. | `hubctl`; shown in `env.example` | `hubctl` |
| `POS_AMI_HOST` | Where the PBX's manager interface answers (`pbx`, the tunnel, on a hub). Without it the hub watches no desk phones. | From `/opt/pos/.env`, to `api`. | `hubctl`; shown in `env.example` | `pos.phones.deskphones` |
| `POS_AMI_PORT` | Its port. Where nothing names one: 5038, or 5039 with `POS_AMI_TLS`. | From `/opt/pos/.env`, to `api`; `5038` when the file does not say. | By hand | `pos.phones.deskphones` |
| `POS_AMI_USER` | The manager-interface user the hub signs in as (`pos`). | From `/opt/pos/.env`, to `api`; `pos` when the file does not say. | `hubctl`; shown in `env.example` | `pos.phones.deskphones` |
| `POS_AMI_SECRET` | That user's secret. `hubctl pbx link` asks for it and never shows it. | From `/opt/pos/.env`, to `api`. | `hubctl`; shown in `env.example` | `pos.phones.deskphones`, `hubctl` |
| `POS_AMI_TLS` | `1` when the manager interface is reached over TLS and not through the tunnel. | From `/opt/pos/.env`, to `api`. | By hand | `pos.phones.deskphones` |
| `POS_PBX_RECORDINGS` | `user@host` of the PBX the recorded calls are fetched from. `hubctl pbx recordings link` writes it. | From `/opt/pos/.env`, to `api`. | `hubctl`; shown in `env.example` | `pos.phones.recordings` |
| `POS_PBX_RECORDINGS_DIR` | The folder with the key and host key for that (`/pbx-recordings`). | **Not from the hub's file.** | Nobody on a hub | `pos.phones.recordings` |
| `POS_RECORDINGS_CACHE` | Where a recording somebody listened to is kept. Without it the machine's folder for passing things. | Set by the compose file for `api`: `/recordings`. | Nobody on a hub | `pos.phones.recordings` |
| `POS_APNS_KEY` | The file with Apple's push key, for waking a locked iPhone or iPad when a call comes. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.push.apns` |
| `POS_APNS_KEY_ID` | That key's id. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.push.apns` |
| `POS_APNS_TEAM_ID` | The Apple developer team the key belongs to. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.push.apns` |
| `POS_APNS_BUNDLE_ID` | The app the pushes are for. | From `/opt/pos/.env`, to `api`; `org.chinasky.posApp` when the file does not say. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.push.apns` |

## Maps and delivery

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_MAPS` | Which map service a delivery's distance is asked of (`geocodio` unless set). | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.maps` |
| `POS_MAPS_KEY` | That service's key. Without one no distance is looked up. `hubctl maps key` writes it. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.maps` |
| `POS_MAPS_URL` | Another address for that service than its own, for a test. | **Not from the hub's file.** | Nobody on a hub | `pos.maps` |
| `POS_MAPS_DAILY` | The most it is asked in a day (500 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_GOOGLE_KEY` | Google Maps' key: the second service, asked when the first gives no distance, and for live traffic and the list of addresses where those are on. `hubctl maps google` writes it. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.addresses`, `pos.keys`, `pos.maps` |
| `POS_MAPS_GOOGLE_DAILY` | The most Google is asked for a distance in a day (100 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_GOOGLE_URL` | Another address for Google's routes than its own, for a test. | **Not from the hub's file.** | Nobody on a hub | `pos.maps` |
| `POS_MAPS_PLACES_URL` | Another address for Google's list of addresses than its own, for a test. | **Not from the hub's file.** | Nobody on a hub | `pos.addresses` |
| `POS_MAPS_TRAFFIC_DAILY` | The most Google is asked about the roads right now in a day (150 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_SUGGEST_MONTHLY` | The most Google is asked for a list of addresses in a month (9500 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.addresses` |
| `POS_MAPS_SUGGEST_TYPES` | The kinds of place Google's list offers, comma-separated (street addresses, premises and routes unless set; `all` for every kind). | From `/opt/pos/.env`, to `api`. | By hand | `pos.addresses` |
| `POS_MAPS_MAPBOX_KEY` | Mapbox's key, for the list of addresses and the drive. | From `/opt/pos/.env`, to `api`. | By hand, or typed in the app; shown in `env.example` | `pos.addresses`, `pos.keys`, `pos.roads` |
| `POS_MAPS_MAPBOX_MONTHLY` | The most Mapbox is asked for the list in a month (95000 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.addresses` |
| `POS_MAPS_MAPBOX_ROUTES_DAILY` | The most Mapbox is asked how far a delivery goes in a day (500 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_MAPBOX_TRAFFIC_DAILY` | The most Mapbox is asked about the drive right now in a day (500 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_MAPBOX_URL` | Another address for Mapbox than its own, for a test. | **Not from the hub's file.** | Nobody on a hub | `pos.addresses`, `pos.roads` |
| `POS_MAPS_AZURE_KEY` | Azure Maps' key, for the same two. | From `/opt/pos/.env`, to `api`. | By hand, or typed in the app; shown in `env.example` | `pos.addresses`, `pos.keys`, `pos.roads` |
| `POS_MAPS_AZURE_MONTHLY` | The most Azure Maps is asked for the list in a month (47500 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.addresses` |
| `POS_MAPS_AZURE_ROUTES_DAILY` | The most Azure Maps is asked how far a delivery goes in a day (15 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_AZURE_TRAFFIC_DAILY` | The most Azure Maps is asked about the drive right now in a day (15 unless set). | From `/opt/pos/.env`, to `api`. | By hand; shown in `env.example` | `pos.maps` |
| `POS_MAPS_AZURE_URL` | Another address for Azure Maps than its own, for a test. | **Not from the hub's file.** | Nobody on a hub | `pos.addresses`, `pos.roads` |
| `POS_MAP_TILES` | Where the squares of the small map in a text's link preview come from (OpenStreetMap's unless set). | **Not from the hub's file.** | Nobody on a hub | `pos.api.app` |

## Online orders and texts

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_GLORIAFOOD_KEY` | The key the hub asks GloriaFood for new orders with. `hubctl online key` writes it. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.online.gloriafood`, `hubctl` |
| `POS_GLORIAFOOD_PUSH_KEY` | The key GloriaFood's own pushes of an order carry. The push door is shut until the hub has one. `hubctl online push key` writes it. | From `/opt/pos/.env`, to `api` and `door`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys`, `pos.online.gloriafood`, `hubctl` |
| `POS_DOOR_BIND` | Where the push door listens: the hub itself unless set; `0.0.0.0` opens it to the restaurant's network. | From `/opt/pos/.env`, taken by the compose file itself. | By hand; shown in `env.example` | the compose file |
| `POS_DOOR_TO` | Where the push door hands a push on to: the API. | Set by the compose file for `door`: `http://api:8000`. | Nobody on a hub | `pos.online.door` |
| `POS_DOOR_URL` | The push door as the API reaches it (`http://door:8090`). | **Not from the hub's file.** | Nobody on a hub | `pos.online.wayin` |
| `POS_DOOR_DIR` | The folder the API tells the door of its key in (`/door`). | **Not from the hub's file.** | Nobody on a hub | `pos.online.door`, `pos.online.wayin` |
| `POS_TUNNEL_TOKEN` | A Cloudflare Tunnel's token, the built-in way in for those pushes. `hubctl online tunnel token` writes it. | From `/opt/pos/.env`, to `api`. | `hubctl`, or typed in the app; shown in `env.example` | `pos.keys` |
| `POS_TUNNEL_DIR` | The folder the API leaves the tunnel its token in (`/tunnel`). | **Not from the hub's file.** | Nobody on a hub | `pos.online.tunnel`, `pos.online.wayin` |
| `POS_TUNNEL_IMAGE` | Another image to take Cloudflare's tunnel program from at `hubctl update` than the version `backend/Dockerfile` names. | From `/opt/pos/.env`, read by `hubctl`. | By hand; shown in `env.example` | `hubctl` |
| `POS_MESSAGING` | Names no texting service any more: Twilio is typed in the app, and anything but `log` here is warned about at the start. | From `/opt/pos/.env`, to `api`; `log` when the file does not say. | By hand | `pos.messaging` |

## The old DOS POS

| Setting | What it says | On a hub | Set by | Read by |
| --- | --- | --- | --- | --- |
| `POS_OLDPOS_DIR` | Where the mirror of the old DOS POS's order file is. With it the API puts the orders the old POS's relay sends on this POS; without it, it looks at nothing. `hubctl oldpos on` writes it (`/oldpos`). | From `/opt/pos/.env`, to `api`. | `hubctl` | `pos.api.oldpos`, `pos.oldpos.cable` |
| `POS_OLDPOS_PORT` | The hub's serial port the cable from the old POS's network is on, best by its `/dev/serial/by-id` name. `hubctl oldpos on` writes it. | From `/opt/pos/.env`, taken by the compose file itself. | `hubctl` | the compose file |
| `POS_OLDPOS_BAUD` | That cable's speed, the same as the relay's `BAUD=` (38400 unless set). | From `/opt/pos/.env`, taken by the compose file itself. | `hubctl` | the compose file |
| `POS_OLDPOS_FOLDER` | The old POS's `WELLGIN` folder on this computer, where its DOSBox-X stations keep the day's file. Mounted read-only into `oldpos-folder`, which reads it in place of the cable. `hubctl oldpos on <folder>` writes it. | From `/opt/pos/.env`, taken by the compose file itself. | `hubctl` | the compose file |
| `POS_OLDPOS_GID` | The group of that folder, which `oldpos-folder` is given so that it may read the stations' files. `hubctl oldpos on <folder>` writes it. | From `/opt/pos/.env`, taken by the compose file itself. | `hubctl` | the compose file |
| `POS_OLDPOS_PRINT` | `off`: the old POS's orders go on this POS and print nothing here, because the old POS prints its own. `on` (unless set): they print here. `hubctl oldpos on <folder>` writes `off`; `hubctl oldpos print` changes it. | From `/opt/pos/.env`, to `api`; `on` when the file does not say. | `hubctl` | `pos.api.oldpos` |

## What a hub's file cannot set

24 of the names above are read by the backend and handed to no service, so on a hub each has the value
given under "What it says" and a line in `/opt/pos/.env` does not change it. The list is held by the same
test (`NOT_FROM_THE_FILE`): a new setting has to be handed on in the compose file or be put on it.

`POS_CJK_FONT`, `POS_DOOR_DIR`, `POS_DOOR_URL`, `POS_FACE_DETECTOR`, `POS_FACE_MODELS`, `POS_FACE_RECOGNIZER`,
`POS_FACE_STRONG`, `POS_FACE_THREADS`, `POS_FACE_THRESHOLD`, `POS_FACE_VERIFY`, `POS_FLOOR`, `POS_KEYS_FILE`,
`POS_MAPS_AZURE_URL`, `POS_MAPS_GOOGLE_URL`, `POS_MAPS_MAPBOX_URL`, `POS_MAPS_PLACES_URL`, `POS_MAPS_URL`,
`POS_MAP_TILES`, `POS_MENU`, `POS_PBX_RECORDINGS_DIR`, `POS_PRICING`, `POS_TAX_PROFILE`, `POS_TLS_DIR`,
`POS_TUNNEL_DIR`.

## What is on this page and what is not

90 names: 76 the backend reads, and 14 more that only the hub's own files take. Not here: the
variables `hubctl` and `bootstrap.sh` keep for themselves while they run (`POS_HOME`, `POS_BACKUPS` and the
like), which are no setting of a hub's.
