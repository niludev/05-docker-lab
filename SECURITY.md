## Docker

### Checked

- The final image has no `.env`. `docker exec app ls -a /app` shows only `alembic.ini`, `migrations` and `requirements.lock`.
- `.env` and `.env.*` are listed in `.dockerignore` (and in `.gitignore`), so `COPY . .` in the builder stage cannot put them into an image layer.
- The app process runs as the non-root user `appsvc` (`docker exec app id` shows `uid=999(appsvc)`).
- The final image has no source code, tests or docs, and only the packages the wheel needs (23 packages, against 56 in the single-stage image).
- Package versions come from `requirements.lock` (constraints), so two builds give the same versions.

### Done

- Multi-stage build: build tools and project files stay in the builder stage.
- Non-root user (`USER appsvc`) after all installs.
- Secrets are passed with `--env-file`, not with `-e` in the command, so the password is not in the shell history.
- No real secret in the `Dockerfile`, the image, the commands or Git. The password used in the lab is a lab password.

### Left on purpose (known risks)

- **`--network host`.** The container shares the network of the machine. The app listens on `0.0.0.0:8000`, so it answers on every address of the machine, and a container that is taken over could reach services that listen only on `127.0.0.1` (like PostgreSQL). It is temporary until Docker Compose with its own network (week 7).
- **`--env-file` is not a vault.** Anyone with access to Docker can read the variables of a running container with `docker inspect`.
- **Docker access is root access.** `docker` is run with `sudo`, and the user is not in the `docker` group.
- **The base image tag moves.** `python:3.12-slim` is not pinned by digest, so a later build can have a different base. Debian packages in it can have known vulnerabilities.
- **No image scan yet.** Trivy comes in week 8.
- **Migrations from the container** are not tested yet.

### Not done yet

- `gitleaks` on the branch with the Docker files (run it before the pull request).