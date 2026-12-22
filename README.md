# 05-docker-lab (Run with Docker)

The app can run as a container. The image is built in two stages (multi-stage build):

1. **builder:** builds the project into a wheel (`.whl` file).
2. **runtime:** starts from a clean `python:3.12-slim`, installs the wheel with the exact versions from `requirements.lock`, copies `alembic.ini` and `migrations/`, and runs as the non-root user `appsvc`.

The final image has no source code, no tests and no docs. The base image choice is explained in [ADR-0002](ADR-0002.md).

### Requirements

- Docker Engine on the machine that runs the container.
- PostgreSQL running on the **same machine**, listening on `127.0.0.1:5432`, with the role and database from the setup above.
- A `.env` file in the repo root. Copy `.env.example` and set `DATABASE_URL`. **Do not put quotes around the values.** Docker keeps the quotes as part of the value and the app would fail.

### Build

Run this in the repo root (the folder with the `Dockerfile`):

```
sudo docker build -t app-sample:0.2.0 .
```

### Run

```
sudo docker run -d --name app --network host --env-file .env app-sample:0.2.0
```

- `--network host` makes the container use the network of the machine. Then `localhost:5432` inside the container is the PostgreSQL of the machine. This is **temporary**. It removes network isolation, and the app listens on all addresses of the machine. It will be replaced by Docker Compose with a separate PostgreSQL container.
- `--env-file .env` gives the variables to the container without putting the password in the command or the shell history.

### Check

```
curl -i http://127.0.0.1:8000/health
```

Expected: `200 OK` and `{"status":"ok"}`. If the database is not reachable the app answers `503`.

To see which user runs the app: `sudo docker exec app id`. Expected: `appsvc`, not `root`.

### Stop and remove

```
sudo docker rm -f app
```

### Notes

- Measured on the test VM (2026-12-22): the multi-stage image is 310 MB, the single-stage image was 380 MB. It also has 23 Python packages instead of 56, because only what the wheel needs is installed.
- `alembic.ini` and `migrations/` are in the image so migrations can be run from it. Running them from the container is **not tested yet**.
- `docker` is used with `sudo` on purpose. Access to Docker is the same as root access on the machine.

### What I learned, and one thing that broke

- A multi-stage build keeps what was needed only for building out of the final image.
- `WORKDIR /aap` (a typo for `/app`) gave **no error**. Docker just created another folder. I found it only by reading the file with `cat`.