# Week 6: Running a container (ports, environment, logs)

Date: 2026-12-17. All commands run on the VM.

## 1. Big picture

- A container has its **own network**, separate from the VM.
- `127.0.0.1` inside a container means **the container itself**.
- The app must listen on `0.0.0.0` inside the container.
- `-p` connects a port on the VM to a port in the container.

```
VM
  curl 127.0.0.1:8000
        |
        |  -p 127.0.0.1:8000:8000
        v
  [ container ]
    eth0  ->  uvicorn on 0.0.0.0:8000
    lo    ->  127.0.0.1
```

## 2. Concepts

| Term | What is it? | Why / what does it do? | Without it |
|---|---|---|---|
| Network namespace | A separate network space: own interfaces, IP and ports | Containers do not mix with each other or the VM | Ports are shared and can clash |
| Interface | A network "door" in Linux (physical or virtual) | Data goes in and out through it | No network traffic |
| `lo` (loopback) | A virtual interface with `127.0.0.1` | Programs in the same namespace talk to each other | Local connections fail |
| `eth0` (in container) | A virtual network card | Traffic from outside enters here | The container cannot be reached |
| `veth` pair | A virtual cable with two ends | Connects the container to `docker0` | No path between them |
| `docker0` | A virtual switch on the VM | Default Docker network (bridge) | Containers on the default network are not connected |
| `0.0.0.0` (listening) | "All my IPv4 interfaces" | The app accepts traffic coming through `eth0` | With `127.0.0.1` only, outside requests fail |
| Port | A number for one program on a system | IP finds the system, port finds the program | Programs cannot be told apart |
| Environment variable | A `NAME=value` setting for a process | Gives config to the app without changing the image | This app crashes without `DATABASE_URL` |

The virtual network card has no hardware. The Linux kernel creates it, and Docker sets it up when you run `docker run`.

## 3. Understanding `-p`

```
-p 127.0.0.1:8000:8000
   VM address : VM port : container port
```

| Form | Who can connect? |
|---|---|
| `-p 127.0.0.1:8000:8000` | Only programs on the VM |
| `-p 8000:8000` | Anyone who can reach the VM over the network |
| `-p 127.0.0.1:9000:8000` | On the VM, use port `9000`. The app still uses `8000` |

## 4. Commands

| Command | What it does |
|---|---|
| `sudo docker run -d --name app -p 127.0.0.1:8000:8000 -e DATABASE_URL=... app-sample:latest` | Create and start a container |
| `sudo docker ps` | List running containers |
| `sudo docker ps -a` | List all containers, also stopped ones |
| `sudo docker logs app` | Show what the app printed (works after it stops) |
| `sudo docker rm app` | Remove a stopped container |
| `sudo docker rm -f app` | Force: stop and remove |
| `curl -i http://127.0.0.1:8000/health` | Call the health check and show the status |
| `ip -br addr show docker0` | Show the `docker0` interface |
| `ip -br addr show lo` | Show the loopback interface |

| Option | Meaning |
|---|---|
| `-d` | Run in the background |
| `--name` | Give the container a name |
| `-p` | Publish a port |
| `-e` | Set an environment variable |

## 5. What we broke

| Test | Symptom | Where we saw it | Cause |
|---|---|---|---|
| No `-e` | `Exited (1)` | `docker ps -a`, `docker logs` | `KeyError: 'DATABASE_URL'` |
| Fake `DATABASE_URL` | `503` | `curl`, `docker logs` | No database reachable inside the container |
| No `-p` | `Failed to connect`, `PORTS` empty | `curl`, `docker ps -a` | No port open on the VM |

## 6. How to debug

| You see | Did the request reach the app? | Check |
|---|---|---|
| `Failed to connect` | No | Is the container `Up`? Is `-p` there? Is the port right? |
| `503` | Yes | Logs, then the database |
| `200` | Yes | Healthy |

Steps: `docker ps -a` -> `docker logs` -> `curl`.

## 7. Important points

- `Up` means the process is running. It does not mean the app is healthy.
- A container stops when its main process stops.
- The app log says **what** failed. It may not say **why**.
- VM shell variables do not go into the container by themselves.
- Never put a real password in a Dockerfile, an image or a chat. We used a fake one.
- `127.0.0.1` in `-p` is the **VM**. `localhost` in `DATABASE_URL` is the **container**.

## 8. Questions and answers

**Q: The app listens on `127.0.0.1` inside the container, with `-p 8000:8000`. Does `curl` from the VM work?**
A: No. The app listens only on the container's loopback, but the request arrives on `eth0`.

**Q: Does a container have a physical network card?**
A: No. It has a virtual one, one end of a `veth` pair.

**Q: PostgreSQL runs on the VM. Why can the container not reach it with `localhost`?**
A: `localhost` is the container itself. PostgreSQL is on the VM.

**Q: The container is `Up` but `curl` says `Failed to connect`. Why?**
A: In our test there was no `-p`, so nothing listened on that VM port.

**Q: What is the difference between `503` and `Failed to connect`?**
A: `503`: the app answered with an error. `Failed to connect`: no connection was made.

**Q: Why did the container show `Exited (1)`?**
A: `DATABASE_URL` was missing, so the app crashed at start.

## 9. From block 3: folder vs Python package

| Name | What is it? |
|---|---|
| `app-sample` (with `-`) | The folder of the whole project |
| `app_sample` (with `_`) | The folder of the Python code, inside `src` |

`COPY . .` with `WORKDIR /app` copies the **content** of `app-sample` into `/app`. So `src/app_sample/` becomes `/app/src/app_sample/`.