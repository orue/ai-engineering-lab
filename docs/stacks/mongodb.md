# MongoDB

<!-- cspell:words Haswell pymongo -->

A document database. Instead of tables with fixed columns, it stores JSON-like documents, and each one can have its own fields. Good for data whose shape changes, or that arrives as JSON from an API.

**Not verified on a real server.** This page follows the installer and definitions, and a local Docker run.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 3 (optional) / 1-database |
| You learn | Document databases, NoSQL data modeling |
| RAM | about 1 GB (hard limit 1.5 GB) |
| Depends on | nothing |
| Works with | JupyterLab, Pipelines |
| Cloud equivalent | DocumentDB |

There is no web UI on the server. You browse the data with **MongoDB Compass**, a desktop app on your own computer, or with `mongosh`, the shell. See the [access guide](../access/mongodb.md).

## Before you install

MongoDB needs a recent CPU: AVX on x86_64 (Intel Haswell or AMD Bulldozer and later), ARMv8.2-A on ARM. A Raspberry Pi 4 can't run it. The installer checks and asks before going on.

## Install

Menu: **Install a stack → MongoDB**, or:

```bash
./scripts/install-mongodb.sh
```

It adds `MONGO_INITDB_ROOT_USERNAME` (`admin`) and `MONGO_INITDB_ROOT_PASSWORD` (generated) to `.env`. MongoDB creates that user the first time it starts on an empty volume. Changing them in `.env` later changes nothing; change the password in `mongosh` first ([below](#when-it-breaks)), then in `.env`.

## Check it

```bash
./scripts/health.sh
```

`ailab-mongodb` should be running and healthy. Then log in with the shell inside the container:

```bash
docker exec -it ailab-mongodb mongosh -u admin -p --authenticationDatabase admin
```

It asks for the password. `show dbs` should list `admin`, `config` and `local`.

## Connect

The connection string, for Compass, `mongosh` and code:

```text
mongodb://admin:<password>@<server>:27017/?authSource=admin
```

The password is `MONGO_INITDB_ROOT_PASSWORD` in `.env` (menu: **Edit settings (.env)**). From other containers on this server, use `ailab-mongodb:27017` instead of `<server>:27017`.

## Use it from JupyterLab

The driver isn't in the image, so install it in a cell. Paste the password, or add it to JupyterLab's environment as the [Qdrant page](qdrant.md#use-it-from-jupyterlab) does for its key.

```python
%pip install -q pymongo
```

```python
from pymongo import MongoClient

client = MongoClient("mongodb://admin:<password>@ailab-mongodb:27017/?authSource=admin")
books = client["demo"]["books"]

books.insert_many([
    {"title": "Dune", "year": 1965, "tags": ["sci-fi"]},
    {"title": "Emma", "year": 1815},
])
print(books.find_one({"tags": "sci-fi"}, {"_id": 0}))  # {'title': 'Dune', 'year': 1965, 'tags': ['sci-fi']}
```

The database and the collection are made on the first insert. The root user can do anything; for an app, make a user with rights on its own database only (`db.createUser` in `mongosh`).

If JupyterLab runs on another server, use `<mongodb server>:27017`.

## How it fits

- Container `ailab-mongodb`, networks `ailab-mongodb` and `ailab-net`. Port 27017.
- Volume `ailab-mongodb-data` holds the data (`/data/db`).
- Image `mongo:9.0.9`.
- The user and password are written from `.env` into `mongodb.env` on each install and update. Edit `.env`, not that file.

## Upgrade MongoDB

**Upgrade images** never changes MongoDB's version. MongoDB can only move up one major version at a time, after its feature compatibility version is set; a bigger jump leaves a volume that won't start. To upgrade by hand, do this for each major version in turn (9.0 → 10.0, then 10.0 → 11.0, …):

1. Back up first ([below](#back-up-and-remove)).
2. Set the feature compatibility version to the major version running now. In `mongosh`, as admin, the first line shows it and the second sets it:
   ```js
   db.adminCommand({ getParameter: 1, featureCompatibilityVersion: 1 })
   db.adminCommand({ setFeatureCompatibilityVersion: "9.0", confirm: true })
   ```
3. In the repo, change the tag to the next major's latest release (`mongo:10.0.x`) in `scripts/stacks/mongodb.sh`, `quadlets/mongodb/ailab-mongodb.container` and `compose/mongodb/compose.yaml`. Commit and push, `git pull` on the server, then run `./scripts/install-mongodb.sh`. Don't use an image pin for this: if the repo's tag later changes, the pin is dropped and the server goes back to the repo's version.
4. Check it's healthy, then set the feature compatibility version to the new major (`"10.0"`) before the next step.

Read MongoDB's [upgrade notes](https://www.mongodb.com/docs/manual/release-notes/) for each version first.

## Back up and remove

**Back up now** saves the data volume. Like PostgreSQL's, a volume copied while the database runs may not restore cleanly, and there is no automatic dump for MongoDB. For a clean copy, stop MongoDB first, or make a dump by hand:

```bash
docker exec ailab-mongodb sh -c 'mongodump -u admin -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --archive --gzip' > mongodb.archive.gz
```

Load it back with `mongorestore`. It adds what's missing and skips documents that are already there:

```bash
docker exec -i ailab-mongodb sh -c 'mongorestore -u admin -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --archive --gzip' < mongodb.archive.gz
```

Restore from a volume backup has not been tried on a real server.

**Remove a stack → Keep data** leaves the volume, so a reinstall finds your data and the same user. **Delete everything** removes it for good.

## When it breaks

| Problem | Fix |
|---|---|
| `Authentication failed` | Wrong password, or `authSource=admin` missing from the string. The password is the one the volume was made with |
| You changed `MONGO_INITDB_ROOT_PASSWORD` and logins still use the old one | Change it in `mongosh`: `db.getSiblingDB("admin").changeUserPassword("admin", passwordPrompt())`, then in `.env`, then run the installer again |
| Exits at once with `Illegal instruction` | The CPU is too old ([Before you install](#before-you-install)) |
| Exits during startup on a 6.19 to 7.0 kernel | A known MongoDB issue with those kernels. Update the kernel (`uname -r` shows it) and reboot. See MongoDB's [production notes](https://www.mongodb.com/docs/manual/administration/production-notes/) |
| Killed, or restarts under load | The 1.5 GB limit |
| Compass can't connect from your computer | Port 27017 isn't open. See [Accessing the lab](../guides/accessing-the-lab.md), or use a tunnel ([access guide](../access/mongodb.md)) |

## For production

Port 27017 is plain, unencrypted MongoDB, and one root user does everything. There is no replica set (a second live copy, also needed for transactions and change streams), TLS or backup other than the volume copy. See [Known limits](../guides/production-limits.md).
