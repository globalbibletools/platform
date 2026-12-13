# Global Bible Tools

## Vision

Our goal is to build biblical Hebrew and Greek study tools for the global church. Read more at [globalbibletools.com](https://globalbibletools.com)

## Roadmap

### Current Work

#### Reader's Bible

The first step is to build a platform where volunteers can translate each word of the Bible into the languages of the world.
The result will power a public facing digital Reader's Bible to augment [Hebrew](https://www.youtube.com/@AlephwithBeth) and [Greek](https://www.youtube.com/@AlphawithAngela) video lessons.
This work is in progress and more details can be found in the [GitHub project](https://github.com/orgs/globalbibletools/projects/1/views/1).

#### Study App

We are working on a [Flutter study app](https://github.com/globalbibletools/study-app) to make the translated glosses available.

### Future Work

#### Additional Resources

We intend to build similar interfaces to translate the following resources for the study app:

- **Lexicons**: Users will be able to learn, in their own language, the breadth of meaning for a Hebrew or Greek word.
- **Grammars**: Users will be able to learn, in their own language, the grammatical structure of Hebrew and Greek in their language.
- **Textual Criticism Notes**: Users will be able to learn, in their own language, about the variants in the manuscript evidence for the Hebrew and Greek scriptures.

## Contributing

We are excited to add new contributors! If you are interested,
please review our [contributing guidelines](https://github.com/globalbibletools/platform/blob/main/.github/CONTRIBUTING.md) to get started.

## Docker

Both the database and dev server can be run from a docker container using the command:

```bash
docker compose up
```

If you have added new node_modules, you need to run:

```bash
docker compose up --build
```

To reset the database and rebuild from scratch, run:

```bash
docker compose down
docker volume rm platform_db-data
docker compose up
```

To get a shell in a container run:

```bash
docker exec -it [platform-db-1|platform-server-1] [bash|sh]
```

## Database

If you are using docker, then you shouldn't need to set up the database.
It will be set up for you when you start the docker image.

This project targets PostgreSQL 18. The `pg_dump`/`pg_restore`/`psql` client
tools you use must be from PostgreSQL 18, or you can run the commands below
inside the `db` container (e.g. `docker compose exec db ...`), which already has
PG18 client tools installed.

### Set up database

When running database commands from the db container, use `/db/` instead of `packages/db/` because the db package is mounted at the root of the container.

Restore the database schema:

```bash
psql DATABASE_URL -f db/scripts/schema.sql
```

Restore the database seed data and rebuild materialized views:

```bash
pg_restore -Fc --format=custom --dbname=DATABASE_URL db/scripts/data.dump
psql --dbname=DATABASE_URL -f db/scripts/refresh_views.sql
```

Export the latest database schema:

```bash
pg_dump --no-owner --schema=public --schema-only DATABASE_URL > db/scripts/schema.sql
```

Export the latest database seed data:

```bash
pg_dump -Fc --data-only DATABASE_URL > db/scripts/data.dump
```

### Migrations

Migrations are stored in `db/migrations` in order. The files are named with a timestamp and a description.
We will run these manually in production as needed.

```bash
psql DATABASE_URL -f db/migrations/{migration}.sql
```

### Entity Relationship Diagram

Export an entity relationship diagram for the entire database using the following command. We use this to build the (Database Model page)[https://github.com/globalbibletools/platform/wiki/Database-Model] in the wiki.

```bash
psql DATABASE_URL -f db/scripts/generate_diagram.sql -o diagram.txt
```

## Licenses

The source code for this app is available under the [MIT No Attribution (MIT-0)](https://opensource.org/license/mit-0) license as stated in the [LICENSE](https://github.com/globalbibletools/study-app/blob/main/LICENSE) file.

However, the app also makes use of other resources that are not covered by the MIT-0 license:

- SBL Hebrew/Greek font. Non-commercial use allowed. See the license in the [assets/fonts](https://github.com/globalbibletools/study-app/tree/main/assets/fonts) folder.
- [UBS Dictionary of Biblical Hebrew/Greek](https://github.com/ubsicap/ubs-open-license/tree/main/dictionaries): [Creative Commons Attribution-ShareAlike 4.0 International License](https://creativecommons.org/licenses/by-sa/4.0/).
