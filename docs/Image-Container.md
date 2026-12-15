# Week 6: Image and Container

Date: 2026-12-15 (Tue). Where: VM (Ubuntu Server 26.04, Docker Engine from the official apt repo). Always `sudo docker`, because membership in the `docker` group is effectively root.

## 1. Goal

Understand the difference between an **image** and a **container**, what a **registry** is, and see with your own eyes that a container uses the **kernel of the system it runs on**, not a kernel of its own.

Done when you can say: why `uname -r` is the same inside and outside the container, and what the difference between image and container is.

---

## 2. Concepts (what / why / what it does / what without it)

### 2.1 Image
- **What:** a stored package of files: the files of a small system, the program, and start settings (for example the default command). It does not contain a kernel. Closest known thing: a program file on disk such as `/usr/bin/python3`, except that an image carries all the files the program needs.
- **Why:** so the program runs with exactly the same files everywhere (your VM, the VPS, a colleague's machine).
- **What it does:** it is a fixed template. It does not run by itself. Every container is created from an image. **Read-only and fixed** means: its content does not change after it was built. A change means a new image (new digest).
- **Without it:** you would install Python and libraries by hand on every machine, as you did on the VPS in week 5, and end up with version differences ("it worked on my machine").

### 2.2 Container
- **What:** a running (or stopped) instance of an image. It is a process that the host kernel has limited (namespaces and cgroups, block 1). Docker puts a thin **writable layer** on top of the read-only image files for this one container.
- **Why:** a program must be able to write files (logs, temp files, output). The image is read-only, so each container gets its own writable layer.
- **What it does:** runs the main process. Everything you create or change goes into the writable layer. The image stays untouched.
- **Without it:** an image would only be a stored package and nothing would run. If containers wrote directly into the image, one container could break the files of all others.

### 2.3 Registry
- **What:** a server that stores and distributes images. For images it plays the role GitHub plays for code. **Docker Hub** is the public default registry.
- **Why:** an image has to get from where it is built to where it runs.
- **What it does:** `pull` downloads an image from a registry to the VM. `push` uploads an image (week 8 with our own registry).
- **Without it:** you would copy image files to every server by hand, with no versions and no shared place.

### 2.4 Tag and digest
- Image name `python:3.12-slim`: `python` is the image name, `3.12-slim` is the **tag** (a version label: Python 3.12 on a base system with fewer packages).
- No tag given means Docker uses `latest`. `latest` is only the name of a tag. It does not guarantee "newest".
- A tag can later be moved to another image. The **digest** (`sha256:...`) is a hash of the exact content and does not change. The first 12 characters of the digest are shown as `ID` in `docker image ls`.
- In block 6 we tag our own image `0.2.0`, not `latest`.

---

## 3. Details

### 3.1 One image, many containers
All containers of an image read the same read-only files. Each has its own writable layer and its own process.

| | Shared between containers | Own for each container |
|---|---|---|
| Image files | yes, read-only | |
| Writable layer | | yes |
| Process | | yes |

Example (numbers are made up): image 100 MB, 10 containers. Without sharing: 10 x 100 = 1000 MB. With Docker: 100 MB once, plus a small writable layer per container (almost empty at the start). A VM, in contrast, has its own full disk and system.

### 3.2 Where the image comes from when you do not write an address
`sudo docker run hello-world` does two things you did not ask for explicitly:
1. `run` checks the local image store of the VM. If the image is missing, the daemon **pulls it automatically**. This is the default behavior.
2. No registry address was written, so Docker expands the name with its default:

| You wrote | Docker understands |
|---|---|
| `hello-world` | `docker.io/library/hello-world:latest` |

`docker.io` is Docker Hub. `library` is the part of Docker Hub for official images. `latest` is the default tag. For another registry you must write its address in front, for example `ghcr.io/name/image`.

### 3.3 What the "OS" inside a container is
"Operating system" has two parts:

| Part | Inside the container | Where it comes from |
|---|---|---|
| Files and programs (`bash`, `cat`, `/etc/os-release`) | Debian 13 (trixie) | the **image** |
| Kernel | the same as on the VM | the **host system** (container has no kernel) |

`/etc/os-release` shows only the files, not the kernel. Equal version strings alone do not prove a shared kernel (two machines can run the same version). The kernel claim was tested with the uptime experiment (section 5.5).

Correction from the voice review: the VM has its own full kernel, booted inside the virtual computer. Your container uses **the kernel of the VM**, not the kernel of your Windows host. Short form: *a container has no kernel; it uses the kernel of the system it runs on.*

### 3.4 Shell and bash
`shell` is the general name for a program that reads your commands and runs them. `bash` is one specific shell. In this block both words meant `bash`.

### 3.5 Two bash processes in one container
After `docker start lab` and `docker exec -it lab bash` there are two separate `bash` processes inside the same container:

| | Came from | Role |
|---|---|---|
| bash no. 1 | `docker start lab` | main process of the container, waits in the background |
| bash no. 2 | `docker exec -it lab bash` | extra process, you type into this one |

`exit` in bash no. 2 closes only that one, and the container stays `Up`. When the main process ends, the container stops. A container is its main process.

---

## 4. Commands

| Command | What it does | Why we used it |
|---|---|---|
| `sudo docker pull python:3.12-slim` | downloads the image from the registry, runs nothing | we need a Python image (same Python 3.12 line as the VPS) |
| `sudo docker image ls` | lists images on the VM with sizes | see what is stored |
| `sudo docker run -it --name lab python:3.12-slim bash` | creates a container from the image and starts `bash` in it | get a terminal inside a container |
| `sudo docker run --name up python:3.12-slim cat /proc/uptime` | runs one command in a new container, then the container ends | one-off command, same pattern as `/hello` |
| `sudo docker ps -a` | lists all containers, also stopped ones | see states and names |
| `sudo docker stop lab` | stops the main process, container and writable layer stay | clean stop *(sends SIGTERM, after about 10 s SIGKILL, from memory)* |
| `sudo docker start lab` | starts a stopped container again, same ID, same writable layer | reuse instead of creating a new one |
| `sudo docker exec -it lab bash` | starts an extra process in a running container | enter a running container |
| `sudo docker exec lab cat /root/note.txt` | runs one command in a running container | check the file without a terminal |
| `sudo docker rm lab` | deletes a stopped container and its writable layer, image stays | clean up, free the name |
| `sudo docker rm lab up youthful_brattain` | several names at once | cleanup of all three leftovers |

Option meanings for `run`:

| Part | Meaning | Without it |
|---|---|---|
| `run` | create a container from an image and start it | nothing starts |
| `-i` | keep keyboard input connected to the process | `bash` gets no input and ends at once, so the container ends |
| `-t` | give the process a terminal (prompt, line editing) | `bash` works but without a prompt, awkward |
| `--name lab` | choose the name | Docker picks a random name like `youthful_brattain` |
| `python:3.12-slim` | which image | Docker does not know what to start |
| `bash` (after the image name) | the command to run instead of the image's default command | the default (Python itself) would start |

Rule: options go **before** the image name. Anything **after** the image name is the command that runs inside the container.

Inside the container: `whoami` (current user), `cat /etc/os-release` (OS name and version files), `uname -r` (kernel version), `echo "hello from lab" > /root/note.txt` (write a file), `cat /root/note.txt` (read it), `exit` (close this shell).

---

## 5. Experiments and results (your real outputs)

### 5.1 hello-world (block 1 carry-over)
- `sudo docker run hello-world`: image not found locally, pulled from Docker Hub, printed `Hello from Docker!`.
- `sudo docker ps -a`: container `youthful_brattain`, `COMMAND "/hello"`, `Exited (0)`. The main program printed text and ended, so the container ended. The container still exists until `rm`.

### 5.2 Pull of `python:3.12-slim`
Output ended with `Status: Downloaded newer image for python:3.12-slim` and `docker.io/library/python:3.12-slim`. The image consists of 6 pieces (layers, explained in block 3). `hello-world` has 2.

### 5.3 `docker image ls`
```
IMAGE                ID             DISK USAGE   CONTENT SIZE   EXTRA
hello-world:latest   8c1bdbe92e92       25.9kB         9.49kB    U
python:3.12-slim     5b5fe805d367        179MB         45.4MB
```
- `ID` equals the first 12 characters of the digest.
- `DISK USAGE` is the size on disk after unpacking, `CONTENT SIZE` the compressed download size *(from memory)*.
- `U` means "in use": a container (even a stopped one) still refers to the image. `hello-world` had `youthful_brattain`.
- The Python image is far bigger than `hello-world` (179 MB vs 25.9 kB): it carries a system and Python, `hello-world` carries one tiny program.

### 5.4 Inside the container
| Check | Result | Meaning |
|---|---|---|
| prompt | `root@9cc...:/#` | `9cc...` is the container ID, used as the hostname |
| `whoami` | `root` | the image sets no other user, Docker runs as root by default. Security topic: non-root user in block 5 |
| `cat /etc/os-release` | Debian GNU/Linux 13 (trixie) | files come from the image, the VM is Ubuntu 26.04 |
| `uname -r` inside | `7.0.0-44-generic` | |
| `uname -r` on VM | `7.0.0-44-generic` | same string |

### 5.5 Proof that the kernel is shared (uptime test)
`/proc/uptime` is written by the kernel. Its first number is the seconds since the kernel started. If the container had its own kernel, its number would be tiny (seconds since the container started). If the kernel is the VM's, the number is about the same as on the VM, a few seconds more because the second command runs later.

Result: you observed that the container shows the VM's uptime, so **the kernel is the VM's**. (The two numbers were not pasted into the chat. Write them into your notes.)

### 5.6 Lifecycle and writable layer experiment
Predictions (yours, both correct):
1. File created in `lab`, then `stop` and `start`: file is still there.
2. After `stop`, `rm lab` and a new `run` from the same image: file is gone.

Observed:

| Step | Result |
|---|---|
| `exec` into `lab`, `echo ... > /root/note.txt` | file created in the writable layer |
| `stop lab`, `start lab`, `exec lab cat /root/note.txt` | `hello from lab`: file still there |
| `stop lab`, `rm lab`, `run --name lab python:3.12-slim cat /root/note.txt` | `cat: /root/note.txt: No such file or directory` |

Reason: `stop` and `start` keep the same container and its writable layer. `rm` deletes the layer. The new container gets a new empty layer, and the image never contained the file. Anything that must survive must not live only in a container's writable layer. The answer is a volume (week 7).

---

## 6. Lifecycle summary

| Command | Container before | After | Writable layer |
|---|---|---|---|
| `run` | does not exist | running | new and empty |
| `stop` | running | stopped | stays |
| `start` | stopped | running | same as before |
| `exec` | running | running | same (extra process) |
| `rm` | stopped | deleted | deleted |

`STATUS` in `ps -a` counts from the **last start**, not from creation (`lab` was created 49 minutes before but showed "Up About a minute").

---

## 7. Questions asked and answers

| question | Answer |
|---|---|
| What is an image, where did `hello-world` come from, who wrote it? | The Docker team wrote a tiny program and published it as an image on Docker Hub. We only pulled it. |
| Who told Docker to fetch it from Docker Hub? | Nobody explicitly. `run` pulls automatically when the image is missing locally, and with no registry address Docker uses `docker.io/library/` by default. |
| What does "10 containers from one image are not 10 full copies of the files" mean? | They share the same read-only image files. Only each container's own writes take extra space. |
| Are shell and bash the same? | Yes here. Shell is the general name, bash is one shell. The real point was that two separate bash processes ran in the container. |
| Why would an equal `uname -r` prove a shared kernel? | It does not by itself. It was only a clue. The uptime test is the evidence. |
| Why does the table say "same VM" in the kernel row? | It meant the kernel is the same one as the VM's. Better table: files from the image, kernel from the VM. |

Predictions of this block and their outcome: image bigger than `hello-world` (correct), prompt shows you are inside the container (correct), user is root (the actual output matched), OS is Debian, not Ubuntu, all containers `Exited` after `stop` (correct), file survives `stop`/`start` (correct), file gone after `rm` (correct).

---

## 8. Mistakes and corrections during the session

- The mentor predicted the old column names (`REPOSITORY`, `TAG`) for `docker image ls`. The newer Docker shows `IMAGE`, `ID`, `DISK USAGE`, `CONTENT SIZE`, `EXTRA`.
- "A container has no full operating system" was stated before it was proven. `/etc/os-release` only shows files. It was withdrawn and proven with the uptime test.
- "Two different systems on one VM" was imprecise: only one system is running. The container only has the **files** of another system.
- `lab` was `Up` because `docker start lab` had been run, not because `exit` failed.

---

## 9. Two other important questions

1. **Why is `uname -r` the same inside the container and on the VM?**
   A container has no kernel of its own. It is just a process on the VM, so it uses the kernel of the VM.
2. **What is the difference between image and container?**
   An image is a fixed, read-only set of files and programs. A container is a running instance of an image (a process) with its own writable layer. If I remove the container, its writable layer and everything written in it is gone. The image stays unchanged.

---