# Week 6: Multi-stage build (smaller and cleaner image)

All commands run on the VM in `~/app-sample`.

## 1. Big picture

- In block 5 the image was built in **one stage**. Everything used to build (source, `tests`, `docs`, build tools, extra packages) stayed in the final image.
- Now the Dockerfile has **two stages**:
  - **Stage 1 `builder`:** builds the app into a **wheel** (`.whl` file).
  - **Stage 2 `runtime`:** starts clean, takes only the result, installs it, and runs as a non-root user.
- The final image is made only from the **last stage**. Stage 1 is thrown away.
- Result on my VM: `multistage` is 310 MB, `latest` (block 5) is 380 MB. `/health` gives `200`. The process runs as `appsvc`.

## 2. `FROM` and stages

`FROM python:3.12-slim AS builder` does three things:

1. Finds the base image (from Docker Hub if it is not on the VM yet). In my build output this step took `0.1s` because the image was already there.
2. Starts a new **stage**: a separate working area whose files are exactly the files of the base image.
3. Gives the stage a name (`builder`). The name is only a label, so later lines can say `--from=builder`.

`FROM` does not build anything new. It only chooses the starting point. The layers of the base image are reused. Each later `RUN` and `COPY` adds a new layer on top (from memory about layer details).

| | stage `builder` | stage `runtime` |
|---|---|---|
| starts from | `python:3.12-slim` | the same `python:3.12-slim` |
| own files | `/app` with the whole project, `/wheels` | user `appsvc`, `/app`, the wheel, the lock file, ... |
| link to the other stage | none | only what we bring with `COPY --from=builder` |

- Both stages start from the same base image but are **two separate working areas**. What one stage changes is not changed in the other stage.
- The base image is not downloaded twice.
- At the end only the **last stage** becomes the final tagged image. The `builder` stage stays in the build cache so the next build is fast, but it is not part of the final image.
- Proof from my work: when the Dockerfile had only stage 1, stage 1 was the last stage. So `app-sample:builder-test` was stage 1 and had `/wheels` inside.
- Both stages use the same Python version, so what we build and what we run are in line.

### What "what changes in one stage is not in the other" means

| Action | Where it happens | Is it in the other stage? |
|---|---|---|
| `COPY . .` (whole project, with `tests` and `docs`) | `builder` | No. `runtime` has no `tests` or `docs` |
| `pip wheel ... --wheel-dir /wheels` creates `/wheels` | `builder` | Not until `COPY --from=builder /wheels /wheels` in `runtime` |
| `useradd ... appsvc` | `runtime` | No. `builder` has no user `appsvc` |
| `pip install` of the dependencies | `runtime` | No. `builder` has no FastAPI installed |
| The base image itself | read-only, shared | Never changed. Each stage only adds layers on top |

## 3. Why multi-stage

- **What:** a Dockerfile with more than one `FROM`.
- **Why:** in block 5, `docker exec app ls -a /app` showed `docs`, `build`, `README.md` and `tests` inside the final image. The app does not need them to run.
- **What it does:** stage 2 starts clean, so only what we name with `COPY` or `COPY --from` gets in.
- **Without it:** the app still works (no error). But the image is bigger, has more files (a bigger attack surface, Trivy in week 8 will report it), and is slower to pull and push.

## 4. The wheel

- **What:** a `.whl` file. A Python package that is **already built**.
- **Why:** building needs tools. Installing a wheel only unpacks files.
- **Without it:** stage 2 would have to build from source again, so the source and the build tools would have to be in stage 2. The point of multi-stage would be lost.

`RUN pip install .` in block 5 did two things in one line:

| Step | What happens |
|---|---|
| Build | pip downloads `setuptools`, reads `pyproject.toml`, builds the package |
| Install | pip copies the built files into the Python packages folder |

- A wheel is the result of the **build** step, saved as a file.
- Build backend of my project (from `pyproject.toml`): `requires = ["setuptools"]`, `build-backend = "setuptools.build_meta"`.
- The `build/` folder in the block 5 image (`bdist.linux-x86_64`, `lib`) is leftover from this build. `build/` is in `.dockerignore`, so it was made inside the image build.

### Where is setuptools needed?

| | Stage 1 `builder` | Stage 2 `runtime` |
|---|---|---|
| Job | build the wheel | install the wheel and run |
| setuptools | needed (building uses it) | not needed |
| Build of my project | happens | does not happen |
| Install | — | happens |

Stage 1 and stage 2 are separate. Setuptools used in stage 1 is not in the final image.

### File name: `app_sample-0.2.0-py3-none-any.whl`

| Part | Meaning |
|---|---|
| `app_sample` | package name |
| `0.2.0` | version, from `pyproject.toml` |
| `py3-none-any` | pure Python, no compiled code, any system (from memory) |

## 5. The command `pip wheel`

`RUN pip wheel --no-deps --wheel-dir /wheels .`

| Part | Meaning |
|---|---|
| `pip wheel` | build a wheel, do not install |
| `--no-deps` | build only my own project, not its dependencies |
| `--wheel-dir /wheels` | put the `.whl` file in `/wheels` |
| `.` | the source to build: the current folder (`/app`) |

- Without `--no-deps`, pip would also download and build wheels of all dependencies into `/wheels`. Not an error, but not our plan.
- Result: `/wheels` has exactly **one** file.

### What is inside `/app` of stage 1, and what is inside the wheel

| | What is inside |
|---|---|
| `/app` folder in stage 1 | the whole project: `src`, `tests`, `docs`, `README.md`, `migrations` ... (except what `.dockerignore` removes, like `.env` and `.git`) |
| the `.whl` file | only what `pyproject.toml` tells setuptools to include |

- `COPY . .` brings the whole project into stage 1. This is only the **input** of the build.
- `pip wheel` builds one package from this input. setuptools puts into the wheel only the files that the project settings name as the package.
- So the wheel does not contain `docs` and `tests` automatically.
- I listed the wheel with `python -m zipfile -l`. It has only `app_sample/__init__.py`, `logs.py`, `main.py` and the `dist-info` metadata. No `tests`, `docs`, `alembic.ini`, `migrations/`.
- So `alembic.ini` and `migrations/` must be copied to stage 2 on their own.

## 6. Dependencies and constraints

`pyproject.toml` declares 6 dependencies **without versions**: `fastapi`, `uvicorn`, `sqlalchemy`, `psycopg[binary]`, `alembic`, `prometheus-client`.

- Installing the wheel installs these 6 and what they need.
- Without versions, pip installs the newest ones. Two builds on different days can give different images. A build should be **repeatable**.
- A **constraints file** gives every package one exact version. In my project it is `requirements.lock`.
- **Without it:** the problem above.

| Option | Meaning |
|---|---|
| `-r file` (requirement) | install everything in the file |
| `-c file` (constraint) | only limit the versions, install nothing by itself |

With `-c`, the wheel decides **what** is installed. The lock file decides **which version**.

## 7. Stage 2, line by line

| Line | Why |
|---|---|
| `FROM python:3.12-slim AS runtime` | clean start. The name is only for readability |
| `RUN useradd --system --no-create-home --shell /usr/sbin/nologin appsvc` | create the non-root user (stage 2 is a new image, so it is written again) |
| `WORKDIR /app` | working folder of stage 2 (written again for the same reason) |
| `COPY --from=builder /wheels /wheels` | take the wheel from stage 1. Without `--from` the source is the project folder on the VM |
| `COPY requirements.lock .` | the `.` is the working folder, so the file goes to `/app/requirements.lock` |
| `RUN pip install -c requirements.lock /wheels/*.whl` | install the wheel with the versions from the lock |
| `COPY alembic.ini .` | needed at runtime, not in the wheel (from the plan: not checked that we run migrations from this container) |
| `COPY migrations ./migrations` | same. `./migrations` is written on purpose (see below) |
| `USER appsvc` | from here the process runs as `appsvc` |
| `CMD [...]` | start uvicorn on `0.0.0.0:8000` |

### What happens to every item of the project

| Item | In stage 2 | Why |
|---|---|---|
| app code (`src/app_sample`) | inside the wheel, installed by pip | the wheel has `main.py`, `logs.py`, `__init__.py` |
| `pyproject.toml` | not copied | only needed to build |
| `requirements.lock` | copied | versions come from it |
| `alembic.ini`, `migrations/` | copied on their own | not in the wheel |
| `tests`, `docs`, `README.md`, `SECURITY.md` | not copied, on purpose | not needed to run |
| `Dockerfile`, `.dockerignore` | not copied | build instructions |

### Directories and `COPY`

When the source of `COPY` is a **folder**, Docker copies the **contents** of the folder, not the folder itself (from Docker docs, from memory). `COPY migrations .` would put all migration files directly into `/app`. So we write `COPY migrations ./migrations`.

### Why two separate `COPY` lines and not one?

- The targets are different: the file goes to `/app/`, the contents of the folder go to `/app/migrations/`.
- `COPY . .` would bring back `tests`, `docs` and everything, and the point of multi-stage would be lost.

### Why these two lines come after `RUN pip install` (cache)

Docker reuses a step from the cache only if that step and all steps before it are unchanged. From the first changed step on, every later step runs again.

| Thing | Changes | Cost of running again |
|---|---|---|
| wheel and `requirements.lock` | when code or versions change | `pip install` downloads, slow |
| `migrations/` | every time I add a migration | — |

- If `COPY migrations` were before `RUN pip install`, every new migration would invalidate the cache of `pip install` for nothing.
- Rule: **what changes less goes higher, what changes more goes lower.**

### Why `useradd` is at the top but `USER` is near the bottom

| Line | What it does | Runs as |
|---|---|---|
| `RUN useradd ... appsvc` | **creates** the user | root |
| `WORKDIR`, `COPY`, `RUN pip install` | prepares the image | root |
| `USER appsvc` | **switches**: later steps and the final process run as `appsvc` | — |
| the uvicorn process at runtime | runs the app | `appsvc` |

- Creating a user only registers it. Nothing runs as that user until `USER`.
- `useradd` is high because it never changes (cache).
- `USER` is low because installing packages needs root. With `USER` before `pip install`, the install would fail with a permission error (from memory).

## 8. How `docker build` runs a `RUN` step, and the `*` question

- `docker build` goes through the Dockerfile one instruction at a time. Each step in the output (`[3/4] COPY . .`) is one instruction.
- For a `RUN` step Docker starts a **temporary container** from the result of the previous step, runs the command in it, saves the changed files as a new layer, and removes the temporary container.
- That temporary container is a small Linux system with its own files and its own shell (`/bin/sh`). It is not the VM.

### Why `*` works in a `RUN` line but not in `docker run ... /wheels/*.whl` from the VM

The shell always expands `*`. The question is **which shell** and **which files it looks at**.

| Where you type it | Which shell expands `*` | Which files it looks at |
|---|---|---|
| `docker run ... ls /wheels/*.whl` on the VM | the shell of the VM, before Docker starts | the VM. `/wheels` is not on the VM, only inside the image |
| `RUN pip install -c requirements.lock /wheels/*.whl` in the Dockerfile | the shell (`/bin/sh`) of the temporary container of this `RUN` step | that container. `/wheels` really exists there |

- On the VM, bash finds no match. By default bash then passes the text `*` unchanged (from memory).
- `docker run` starts the command inside the container **directly, without a shell**. So nobody expands `*`, and Python looks for a file whose name is really `*.whl`.
- That is why I wrote the full file name in `python -m zipfile -l /wheels/app_sample-0.2.0-py3-none-any.whl`.

## 9. Why `sudo docker`

- Docker has a client (`docker`, what I type) and a background service (daemon) that does the real work. The daemon runs as **root**.
- The client talks to the daemon through a special file (socket). Only root and the group `docker` can use it. Without `sudo`: permission denied (message from memory, not checked on my VM).
- Anyone who can run `docker run` can mount the whole VM into a container and read or change any file. So the group `docker` is root-equivalent.
- `sudo` does not add risk. It only makes the power visible each time. The real risk is a wrong command with root rights (for example `-v /:/host`).

## 10. Image names and tags

- An image name is `name:tag`. Example: `app-sample:multistage`.
- `multistage` is a label I chose. It is not a Docker word.
- No tag means `latest`, the default. My block 5 image is `app-sample:latest`.
- If I built again with `latest`, the name would point to the new image and the old image would lose its name (`<none>`), so comparing sizes would be hard.
- `docker tag SOURCE TARGET` gives an existing image a second name. No copy is made, the ID stays the same. I did this: `app-sample:multistage` and `app-sample:0.2.0` are one image. `0.2.0` is the version of the wheel, so the image is now named by version too.

### One image, two names (my question: "were two images made?")

No. `docker images` lists **names** (tags), not images. An image is identified by its **ID**. A tag is only a name that points to an ID.

| Name in `docker images` | ID | Image |
|---|---|---|
| `app-sample:0.2.0` | `ea8bfda10de4` | the same image |
| `app-sample:multistage` | `ea8bfda10de4` | the same image |
| `app-sample:latest` | `6f2a9be70554` | the block 5 image |
| `app-sample:builder-test` | `e84dab1a26fb` | stage 1 only |

- Four names, but **three images**. Two rows with the same ID are one image.
- Both rows show 310 MB, but the data is stored once on disk (from memory, not checked).
- `docker tag` only adds a name. `docker build` makes a new image with a new ID.

## 11. Final Dockerfile (branch `week6-multistage`, not committed yet)

```
FROM python:3.12-slim AS builder

WORKDIR /app

COPY . .

RUN pip wheel --no-deps --wheel-dir /wheels .

FROM python:3.12-slim AS runtime

RUN useradd --system --no-create-home --shell /usr/sbin/nologin appsvc

WORKDIR /app

COPY --from=builder /wheels /wheels

COPY requirements.lock .

RUN pip install -c requirements.lock /wheels/*.whl

COPY alembic.ini .

COPY migrations ./migrations

USER appsvc

CMD ["uvicorn", "app_sample.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

## 12. Commands

| Command | What it does |
|---|---|
| `truncate -s 0 FILE` | make a file empty (size 0) |
| `nano FILE` | edit a file. `Ctrl+O`, `Enter` = save. `Ctrl+X` = exit |
| `cat FILE` | print a file (always check after editing) |
| `grep -n -A3 'text' FILE` | lines with `text`, with line numbers, plus 3 lines after each |
| `sudo docker build -t app-sample:multistage ~/app-sample` | build the image. `~/app-sample` is the build context |
| `sudo docker run --rm IMAGE COMMAND` | temporary container, runs COMMAND instead of `CMD`, then deletes itself |
| `sudo docker run --rm app-sample:builder-test ls /wheels` | list the wheel folder inside the stage 1 image |
| `... python -m zipfile -l /wheels/NAME.whl` | list the files inside a wheel (a wheel is a zip file) |
| `sudo docker images app-sample` | list the images with this name and their sizes |
| `sudo docker tag app-sample:multistage app-sample:0.2.0` | give the image a second name. `multistage` was a test label, `0.2.0` is the version of the wheel. No copy, same ID. Prints nothing on success |
| `sudo docker rm -f app` | stop and remove the container `app` |
| `sudo docker run -d --name app --network host --env-file ~/app-sample/.env app-sample:multistage` | run with the VM network and variables from the file |
| `curl -i http://127.0.0.1:8000/health` | call the health check |
| `sudo docker exec app id` | which user runs the process |
| `sudo docker exec app ls -a /app` | all files in `/app` of the container |
| `sudo docker run --rm IMAGE pip list \| wc -l` | count lines of `pip list` (`wc -l` counts lines) |
| `git status` | state of the repo |
| `git switch -c NAME` | create a branch and go to it |

| Option | Meaning |
|---|---|
| `--no-deps` | do not handle dependencies |
| `--wheel-dir DIR` | where to put wheels |
| `-c FILE` | constraints: limit versions only |
| `-r FILE` | requirements: install everything in the file |
| `--rm` | remove the container when it ends |
| `-t name:tag` | name and tag of the new image |
| `COPY --from=NAME` | take files from another stage |

## 13. Evidence from my VM

| Check | Result |
|---|---|
| `git status` on `main` before starting | clean, up to date with `origin/main` |
| `grep ... 'build-system'` | `setuptools`, `setuptools.build_meta` |
| build of stage 1 only (`builder-test`) | 6.6 s, finished |
| `ls /wheels` in it | `app_sample-0.2.0-py3-none-any.whl` (one file) |
| `python -m zipfile -l` on it | `app_sample/__init__.py`, `logs.py`, `main.py`, `dist-info`. No `tests`, `docs`, `alembic.ini`, `migrations` |
| `grep ... 'dependencies'` | 6 dependencies, no versions |
| full build `multistage` | 20.9 s, finished. `CACHED`: `useradd`, `WORKDIR` (runtime), `WORKDIR` (builder). `COPY . .` ran again, probably because the `Dockerfile` itself is in the folder and changed (not checked). `pip install` took 8.9 s |
| `docker images app-sample` | `latest` 380 MB (content 100 MB), `multistage` 310 MB (content 82.5 MB), `builder-test` 193 MB (content 47.8 MB) |
| difference | 70 MB, about 18% smaller (content size: 17.5 MB, about 17.5%) |
| `curl .../health` | `200`, `{"status":"ok"}` |
| `docker exec app id` | `uid=999(appsvc) gid=999(appsvc)` |
| `docker exec app ls -a /app` | `alembic.ini`, `migrations`, `requirements.lock` only |
| `pip list \| wc -l` | `latest`: 58, `multistage`: 25. So the block 5 image had 33 more packages |

- **Why only 18%:** `builder-test` (base + project + wheel) is 193 MB. The base image `python:3.12-slim` is at most about that. It is the same in both images. Multi-stage only changes what we add on top.
- **Extra 33 packages:** in block 5, `pip install -r requirements.lock` installed everything in the lock file. Now `-c` installs only what the wheel needs. The count is checked. That these packages make all of the 70 MB is not checked (sizes of single packages not seen, names not seen).
- **Warning in `pip list`:** `The directory '/home/appsvc/.cache/pip' ... is not writable ... cache has been disabled`. The user `appsvc` has no home (`--no-create-home`). Harmless for `pip list`.
- `docker tag app-sample:multistage app-sample:0.2.0` printed nothing. `docker images app-sample` then showed both names with the **same ID** `ea8bfda10de4` and the same size: one image, two names (no copy).
- The `EXTRA` column: the legend line of `docker images` says `U` = In Use (a container runs from that image). `multistage` and `0.2.0` have `U` because the container `app` runs on them.
- Not checked: the exact meaning of `DISK USAGE` and `CONTENT SIZE` (my guess: disk space, and compressed size that is pushed and pulled).

## 14. Questions and answers (write your own answers!)

**Q: What is a multi-stage build?**
A: A Dockerfile with several `FROM`. Each starts a stage. Only the last stage becomes the final image.

**Q: What does `FROM` do? Does it build anything?**
A: It chooses the starting image and starts a stage. It builds nothing new.

**Q: Why is the wheel useful?**
A: It is a package that is already built. Installing it needs no build tools. So stage 2 does not need setuptools or the source.

**Q: Where is setuptools needed?**
A: In stage 1, to build the wheel. Not in stage 2.

**Q: Why `--no-deps`?**
A: To build only my own package. The dependencies are installed in stage 2 with the versions from the lock.

**Q: `-r` or `-c`?**
A: `-r` installs everything in the file. `-c` only limits the versions.

**Q: Why do two builds without versions give different images?**
A: pip installs the newest versions each time, and versions change over time.

**Q: Why are `tests` and `docs` not in the new image?**
A: Stage 2 starts clean. Only what I copy with `COPY --from` or `COPY` gets in, and I did not copy them.

**Q: Why are `alembic.ini` and `migrations` copied on their own?**
A: They are not inside the wheel. I checked the file list.

**Q: Why are those two `COPY` lines after `RUN pip install`?**
A: Cache. They change more often. If they were before `pip install`, every change would run `pip install` again.

**Q: Why is `useradd` at the top and `USER` at the bottom?**
A: `useradd` creates the user and never changes. `USER` switches to that user. The installs before it need root.

**Q: Why does `*` work in `RUN` but not in my `docker run` from the VM?**
A: The shell inside the build container expands it there, where `/wheels` exists. The VM shell looks at VM files, where `/wheels` does not exist, and `docker run` has no shell inside.

**Q: Why `sudo docker`?**
A: The daemon runs as root and only root and the group `docker` can reach it. The group `docker` is root-equivalent, so `sudo` makes the power visible.

**Q: Why is the new image smaller, and by how much?**
A: 310 MB against 380 MB, about 18%. No `tests`, `docs` or source in `/app`, and only the packages the wheel needs (23 against 56 packages).

**Q: I ran `docker tag`. Did that make a second image?**
A: No. It added a second name to the same image. Both names have the same ID. I can see this in the ID column of `docker images`.

**Q: What does `U` in the `EXTRA` column mean?**
A: In use: a container runs from that image.

## 15. Mistakes and lessons

- My typos: `COPY ..` (must be `COPY . .`), `--whell-dir` (must be `--wheel-dir`), `WORKDIR /aap` (must be `/app`). The last one gives **no error**. Docker just makes a new folder. Always `cat` the file after editing.
- Mentor mistake: "Inside the build" was loose wording. The right words: inside the temporary container of that step.
