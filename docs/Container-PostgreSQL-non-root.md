# Week 6: Connect the container to PostgreSQL, and run it as non-root

Date: 2026-12-18. All commands run on the VM.

## 1. Big picture

- A normal container has **its own network**. Its `127.0.0.1` is the container, not the VM.
- PostgreSQL listens only on `127.0.0.1:5432` of the VM.
- `--network host` makes the container use the **VM's network**. Then `localhost:5432` reaches PostgreSQL.
- This is **temporary**. In week 7 we use Compose (PostgreSQL in a container, a shared network, names like `db:5432`).
- We also run the app as a **non-root user** (`appsvc`).

```
Normal container (block 4)          --network host (block 5)

VM                                  VM
  lo  127.0.0.1  <- PostgreSQL        lo  127.0.0.1  <- PostgreSQL
  [ container ]                       [ container shares this network ]
    own lo 127.0.0.1 (empty)            127.0.0.1 = the VM's lo
    -> no PostgreSQL -> 503             -> PostgreSQL found -> 200
```

## 2. Ports and listening (from zero)

**Step 1: What is a port?**
Several programs run on the VM at the same time: SSH, PostgreSQL, and later our app. The VM has only one IP address. When data arrives from the network, the system must know which program gets it. A **port** is a number that identifies one program on one machine.

| Thing | Its job |
|---|---|
| IP | finds the machine |
| Port | finds the program inside that machine |

Examples: SSH on `22`, PostgreSQL on `5432`, our app on `8000`.

**Step 2: What does "listen" mean?**
When a program starts, it tells the operating system: "Give me every connection that arrives on port 5432." This is called **listening**.

- Only one program can listen on a given port.
- If no program listens on a port, the connection is refused. This is the `Failed to connect` from block 4.

**Step 3: On which address?**
A program states the port **and** the address:

| Listen address | Who can connect |
|---|---|
| `127.0.0.1:5432` | only programs on the **same machine** |
| `0.0.0.0:5432` | any address that can reach the machine |

PostgreSQL listens on `127.0.0.1:5432`. So only programs on the VM can reach it. That is intended: a database should not be open from outside.

## 3. One machine has several addresses (my real VM)

`ip -br addr`:

| Interface | IPv4 address | Use |
|---|---|---|
| `lo` | `127.0.0.1` | only programs on this machine |
| `enp0s3` | `10.0.2.15` | the network card of the VM |
| `docker0` | `172.17.0.1` | network of normal containers (DOWN when no container runs) |

`ss -tln` (programs that listen):

| Local Address:Port | Program | Meaning |
|---|---|---|
| `0.0.0.0:22` and `[::]:22` | SSH | all addresses of the VM |
| `127.0.0.53:53`, `127.0.0.54:53` | local DNS of the VM | only inside the VM |
| `127.0.0.1:5432` | PostgreSQL | only `127.0.0.1` |

`127.0.0.1` and `10.0.2.15` are **two different addresses** of the same VM. A connection to `10.0.2.15:5432` finds no listener, so it is refused. This is why "use the VM's IP instead of localhost" does not fix the container problem (unless we change PostgreSQL, which we do not want).

## 4. `127.0.0.1` depends on who uses it

`127.0.0.1` is not "the address of the VM". It means "this machine, seen from the program that uses the address". Every separate network (VM, container) has its own `127.0.0.1`.

| Program that uses `127.0.0.1` | It means |
|---|---|
| `curl` run on the VM | the VM |
| app in a normal container | the container itself |
| app in a container with `--network host` | the VM (the network is shared) |
| `-p 127.0.0.1:8000:8000` | the VM (Docker reads it on the VM) |

## 5. `--network host`

- **What:** an option of `docker run`. The container does not get its own network. It uses the VM's network.
- **Why:** `localhost:5432` inside the container is the VM's `localhost:5432`. `DATABASE_URL` stays the same and PostgreSQL stays untouched.
- **What it does:** no `eth0`, no `veth`, no `docker0` path. The app listens directly on a port of the VM. `-p` is not needed.
- **Without it:** the `503` from block 4.

PostgreSQL works with host mode because of **two facts together**:

1. PostgreSQL listens on `127.0.0.1:5432`.
2. With host mode, `127.0.0.1` inside the container is the VM's `lo`.

One fact alone is not enough. Block 4 had fact 1 and still got `503`.

### The cost (network isolation is lost)

"Isolation" means separation: the container sees only its own ports and not the ports of the VM.

| | normal container | `--network host` |
|---|---|---|
| Whose port is `8000` | the container's network | the VM's network |
| Who decides who can connect | us, with `-p 127.0.0.1:8000:8000` | nobody, the app listens on `0.0.0.0` |
| Container reaches `localhost` services of the VM | no | yes |

I saw it myself:

- `ss -tln | grep 8000` showed `0.0.0.0:8000`.
- `curl http://10.0.2.15:8000/health` also gave `200`.

So the app is open on **every address of the VM**. On this VM (NAT) it is not reachable from outside. On a real server it would be. A service on `127.0.0.1` is normally safe because only programs on the machine reach it. With host mode, the container counts as "a program on the machine". If the app has a bug and someone takes control of it, that person can reach those services too.

Note: SSH listens on `0.0.0.0`, so even a normal container could reach it through the VM's address. Host mode matters most for services that listen only on `127.0.0.1`, like PostgreSQL.

## 6. `--env-file`

- **What:** a file with lines `NAME=value`. Docker gives every line to the container as an environment variable.
- **Why:** with `-e NAME=password` the password stays in the shell history. With `--env-file` only the file path is in the command.
- **Without it:** many `-e` options, and the password is in the command line. Worse: someone may `COPY` the `.env` into the image, and the password stays in the layers forever.

**What is a "line"?** One row of a text file. Enter starts a new line.

**Shell vs Docker with quotes** (example `GREETING="hello"`):

| Who reads it | Value | Why |
|---|---|---|
| Shell with `source .env` | `hello` | the shell runs each line as a **command**. In shell language `"..."` only groups text and is removed |
| Docker with `--env-file` | `"hello"` (with quotes) | Docker does not run anything. It reads plain text: everything after the first `=` is the value |

So a `DATABASE_URL="postgresql+psycopg://..."` would break the app. My check: `grep -c '"' ~/app-sample/.env` printed `0` (no line with a double quote). `grep -c` prints a **count**, not the content, so no password is shown.

**Shell history:** the shell saves typed commands in `~/.bash_history` (`history` shows them). A password in a command can be read by anyone who reaches my account, my backups or my copied notes.

**Limit:** anyone with Docker access can still see the container's variables with `docker inspect`. `--env-file` is better, not perfect.

## 7. Run as non-root (`USER`)

- **What:** by default the main process in a container runs as root (`uid=0`). `USER` in the Dockerfile sets another user.
- **Why:** container isolation is not perfect. If the app or the kernel has a bug, root inside the container is more dangerous. It is the same idea as `appsvc` on the VPS in week 5 (least privilege).
- **Without it:** the app runs as root. Tools like Trivy (week 8) and Kubernetes policies flag or reject it.
- **Host mode + root is the worst mix.** That is why both are in one block.

Final Dockerfile (single-stage, block 5):

```
FROM python:3.12-slim

RUN useradd --system --no-create-home --shell /usr/sbin/nologin appsvc

WORKDIR /app

COPY requirements.lock .

RUN pip install -r requirements.lock

COPY . .

RUN pip install .

USER appsvc

CMD ["uvicorn", "app_sample.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

| Part | Meaning |
|---|---|
| `useradd --system` | system account, for a service |
| `--no-create-home` | no home directory |
| `--shell /usr/sbin/nologin` | nobody can log in as this user |
| `USER appsvc` | from here on, the process runs as `appsvc` |

**Order matters:**
- `useradd` is high in the file because it never changes, so the cache stays.
- `USER` is **after** `pip install` because installing packages needs root (from my knowledge, the build worked).
- I changed a line near the top, so only `[1/7] FROM` came from the cache. All later steps ran again (586 s, the export of layers was slow, cause not checked).

**Files in the image:** they stay owned by root. The app only reads them. This is an assumption (normal files are `rw-r--r--`, so "others" can read). The test is the real run: the app started as `appsvc` and `/health` gave `200`.

**Image vs container:** a new `docker build` makes a new **image**. A container that already runs does **not** change. To use the new image, remove the container (`rm -f`) and run again.

## 8. Commands

| Command | What it does |
|---|---|
| `sudo docker run -d --name app --network host --env-file ~/app-sample/.env app-sample:latest` | run with the VM's network and the variables from the file |
| `sudo docker rm -f app` | stop and remove the container |
| `sudo docker ps` / `ps -a` | running / all containers |
| `sudo docker exec app id` | run `id` **inside** the container |
| `sudo docker exec app ls -a /app` | list files (also hidden) in `/app` of the container |
| `curl -i http://127.0.0.1:8000/health` | call the health check |
| `ss -tln` | programs that listen on a port |
| `ss -tln \| grep 8000` | only the lines with `8000` (`\|` sends the output of the left command to the right command) |
| `ip -br addr` | all interfaces and their addresses |
| `sudo docker build -t app-sample:latest ~/app-sample` | build the image from the folder `~/app-sample` (the **build context**) |
| `grep -c '"' file` | count the lines that contain `"` |
| `cat ~/app-sample/.dockerignore` | show the ignore list |

| Option | Meaning |
|---|---|
| `--network host` | use the network of the VM |
| `--env-file FILE` | read `NAME=value` lines from a file |
| `-t name:tag` | name and tag of the new image |

**Build context:** the folder you give to `docker build` (the last argument). Docker reads the `Dockerfile` from it, and `COPY . .` copies from it. `.` means "the folder I am in now". `~/app-sample` is the same folder with its full path, so it works from anywhere.

## 9. What we broke

| Test | Symptom | Where we saw it | Cause |
|---|---|---|---|
| `--env-file ~/app-sample/.envX` (wrong name) | `docker: --env-file: open ...: no such file or directory`, no container ID | terminal at once; `docker ps -a` empty | Docker reads the file **before** it creates the container |

Compare with block 4: without `-e` the container **was created** and then crashed (`Exited (1)`, cause in `docker logs`). With a wrong env-file path it is never created, so there is nothing in `docker logs`.

## 10. Evidence from my VM

| Check | Result |
|---|---|
| `ss -tln` | PostgreSQL on `127.0.0.1:5432` |
| `docker ps` after the host-mode run | `Up`, `PORTS` empty (normal, no `-p`) |
| `curl 127.0.0.1:8000/health` | `200`, `{"status":"ok"}` |
| `ss -tln \| grep 8000` | `0.0.0.0:8000` |
| `curl 10.0.2.15:8000/health` | `200` (open on all addresses) |
| wrong env-file path | error before creation |
| `docker exec app id` (first container) | `uid=0(root)` |
| `docker exec app id` (new image) | `uid=999(appsvc) gid=999(appsvc)` |
| `curl .../health` as `appsvc` | `200` |
| `.dockerignore` | has `.env`, `.env.*`, `.venv/`, `.git/`, `**/__pycache__/`, `dist/`, `.pytest_cache/`, `build/` |
| `docker exec app ls -a /app` | no `.env` in the image. `build` is there: `RUN pip install .` probably creates it (not checked) |

## 11. Important points

- `--network host` is **temporary**. It removes network isolation. Week 7: Compose.
- A program listens on a **port and an address**. `127.0.0.1` and `10.0.2.15` are different addresses.
- `127.0.0.1` means "this machine, seen from the program that uses it".
- `--env-file` keeps quotes. The shell removes them.
- No real password in a Dockerfile, an image, a command, a chat or Git. The password in `.env` here is a lab password.
- `.env` must be in `.gitignore` **and** `.dockerignore`.
- A running container does not change when you build a new image.
- Non-root: `USER` after the installs, never skip it.

## 12. Questions and answers

**Q: Why does the app connect to PostgreSQL with `--network host`?**
A: PostgreSQL listens on `127.0.0.1:5432`. With host mode, `127.0.0.1` in the container is the VM's. Both facts are needed.

**Q: Is `10.0.2.15` the same as `127.0.0.1`?**
A: No. They are two addresses of the same VM. PostgreSQL listens only on `127.0.0.1`, so a connection to `10.0.2.15:5432` is refused.

**Q: How do I know if `127.0.0.1` means the VM or the container?**
A: Ask where the program that uses the address runs.

**Q: What is the cost of host mode?**
A: No network isolation. The app is open on all addresses of the VM. The container can reach services that listen on the VM's localhost.

**Q: Why `--env-file` and not `-e`?**
A: The password is not in the command and not in the shell history. The file must be in `.dockerignore` so it is not copied into the image.

**Q: Why can quotes in the `.env` file break the app with Docker?**
A: Docker keeps them as part of the value. The shell removes them.

**Q: Why run as non-root?**
A: Least privilege. A bug in the app does not give root.

**Q: I built a new image. Why does the old container still run the old one?**
A: A container is created from the image at `docker run`. Remove it and run again.

**Q: Why did all steps run again after I added a line near the top?**
A: From the first changed step on, the cache is not used.