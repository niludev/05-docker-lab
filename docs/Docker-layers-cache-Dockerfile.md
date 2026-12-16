# Week 6: Docker layers, cache, Dockerfile

## 1. What changed from week 5

| Week 4 and 5 (manual) | With Docker |
|---|---|
| Python installed on the server | `FROM python:3.12-slim` |
| Create a venv, `pip install` by hand | `RUN pip install` |
| Copy files with `scp` | `COPY` into the image |
| `ExecStart=` | `CMD` |
| `WorkingDirectory=` | `WORKDIR` |
| `User=appsvc` | `USER` (block 5) |
| `EnvironmentFile=` | `--env-file` or `-e` (at run) |
| `Restart=` | `--restart` |

The VPS did not change. The app there still runs with systemd.

## 2. Concepts

| Term | Meaning |
|---|---|
| Image | Files and settings needed to run the app |
| Container | A running (or stopped) instance of an image |
| Layer | File changes made by one build step |
| Cache | Layers kept from earlier builds, used again |
| Build | Making an image (`docker build`) |
| Run | Starting a container from an image (`docker run`) |
| Build context | The folder given to Docker for the build |

**Cache rule:** if one step changes, that step and all steps after it run again.

**Order rule:** things that change less often go earlier in the Dockerfile.

> Dependencies change less often than code. I copy the lock file and install them first, so a code change reuses the cached dependency layer.

## 3. My Dockerfile

```dockerfile
FROM python:3.12-slim

WORKDIR /app

COPY requirements.lock .

RUN pip install -r requirements.lock

COPY . .

RUN pip install .

CMD ["uvicorn", "app_sample.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

A Dockerfile is not a programming language. Each line is a Docker instruction.

| Instruction | What it does | When |
|---|---|---|
| `FROM name:tag` | Chooses the base image. `slim` = smaller version | build |
| `WORKDIR` | Sets the working folder inside the image (like `cd`) | build, and the container starts there |
| `COPY source destination` | Copies files from the build context into the image | build |
| `RUN` | Runs a Linux command and saves the result | build |
| `CMD` | Default start command of the container | run |
| `ENV NAME=value` | Sets an environment variable | build and run |

## 4. Important points

- `COPY . .`: the first `.` is the project folder on the VM. The second `.` is the working folder in the image.
- `COPY` copies files from the VM folder, not from Git or GitHub.
- `pip install -r requirements.lock` installs the libraries listed in the file.
- `pip install .` installs my app. pip builds a temporary wheel and installs it.
- A wheel is a zip file. Installing it puts normal folders and files into `site-packages`.
- My code is in the image twice: `/app/src/app_sample/` and `site-packages/app_sample/`. The installed one runs. Multi-stage (block 6) will clean this.
- Never put a password in `ENV` or in the image. Give it at run time.

### Environment variables: `ENV` and `-e`

An environment variable is a setting with a name that the app can read. `ENV` is one way to set it. `-e` is another way.

| | `ENV` in Dockerfile | `-e` at run |
|---|---|---|
| Where is it stored? | Inside the image | Only in that container |
| How to change it | Override with `-e`, or change the default and build again | Start a new container with another value |
| Good for | Default values that are not secret | Secrets and values that differ per environment |

- "Without changing code" means the `.py` files stay the same.
- "The image stays the same" means no new build. Use `-e` for this.
- My app does use an environment variable: `DATABASE_URL`. It is not in the Dockerfile, so `history` does not show it. I give it at run time.

Example to understand only:

```text
one image ── run -e DATABASE_URL=<VM database>      -> on the VM
          └─ run -e DATABASE_URL=<server database>  -> on the server
```

## 5. Project folder and package folder

| Name | What is it? |
|---|---|
| `app-sample` (with `-`) | The folder of the whole project |
| `app_sample` (with `_`) | The folder of the Python code, inside `src` |

The `app-sample` folder itself is not copied, only its content. Folders inside keep their names:

```text
app-sample/   ->   /app/
  src/app_sample/main.py   ->   /app/src/app_sample/main.py
```

## 6. `.dockerignore`

A list of files that do not go into the build context. Docker does not read `.gitignore`.

```text
.env
.env.*
.venv/
.git/
**/__pycache__/
dist/
.pytest_cache/
build/
```

`build/` was still in the image. Most likely `pip install .` created it inside the image.

## 7. IP, host and port

| Term | Meaning |
|---|---|
| IP | Which machine |
| Port | Which program on that machine |
| `127.0.0.1` (localhost) | Only programs on the same machine can connect |
| `0.0.0.0` | Listen on all network interfaces |

A container has its own network. Its `127.0.0.1` is not the VM's `127.0.0.1`, so the app listens on `0.0.0.0` inside the container.

## 8. Commands

| Command | What it does |
|---|---|
| `sudo docker build -t app-sample .` | Builds an image named `app-sample` from the current folder |
| `sudo docker image ls` | Lists images on this machine |
| `sudo docker run --rm python:3.12-slim ls /` | Lists the root folder of the image |
| `sudo docker run --rm app-sample ls -a /app` | Lists all files in `/app`, also hidden ones |
| `sudo docker history app-sample` | Shows the build steps and their sizes |
| `sudo docker image inspect app-sample --format '{{json .RootFS.Layers}}'` | Shows the layer IDs |

`--rm` removes the container after it stops. `-t` gives the image a name.

## 9. What I saw

| Item | Result |
|---|---|
| `python:3.12-slim` | 179MB |
| `app-sample` | 380MB (content size 100MB) |
| Biggest step of my Dockerfile | `pip install -r`, 144MB |
| Second build | 4.7s, dependencies were `CACHED` |
| `.env` in the image | No |

- `unpacking to docker.io/library/app-sample` is not an upload. Upload happens only with `docker push`.
- `<missing>` in `history` is not an error. There is no separate image ID for that step.