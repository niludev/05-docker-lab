# Week 6: Containers vs VMs, and installing Docker

Where: VM (Ubuntu Server 26.04, codename `resolute`), reached from WSL.



## 1. The problem

An app needs a specific Python version, libraries and settings. It works on one machine and breaks on another.
We need a way to run apps separated from each other and from the host system. There are two ways: VMs and containers.

---

## 2. Concepts

### 2.1 Virtual Machine (VM)

| Question | Answer |
|---|---|
| What is it? | A full simulated computer with its own operating system and its own kernel. |
| Why does it exist? | To run several fully separate systems on one piece of hardware. |
| How does it work? | A hypervisor (VirtualBox) gives virtual CPU, RAM and disk. A complete OS boots inside. |
| Cost | Gigabytes of disk, boot takes minutes, fixed RAM is reserved (my VM: 4 GB RAM, 25 GB disk). |
| Without it | All apps share one system and can break each other. |

### 2.2 Container

| Question | Answer |
|---|---|
| What is it? | A normal process on the **host kernel**, restricted by the kernel. It has no kernel and no full OS of its own. |
| Why does it exist? | Light (MBs), starts in seconds. |
| How does it work? | The kernel limits what the process can see (namespaces) and how much it can use (cgroups). Its files come from an image. |
| Without it | One VM per app, or apps that collide on one system. |

Key idea: there is no "container" object in the Linux kernel.
**A container is a process + namespaces (what it sees) + cgroups (how much it can use) + its own filesystem (from an image).**

A container lives as long as its main process. When the process ends, the container ends.

### 2.3 Namespaces

What: a Linux kernel feature that gives a process its own separate view of one system resource.
Why: a process in a container must not see the processes, network and files of others.
Without it: a container could see and kill everything on the host.

| Namespace | What it separates | Example |
|---|---|---|
| pid | process IDs | the first process inside a container is PID 1 |
| net | network cards, IPs, ports | `localhost` inside a container is not the host's `localhost` |
| mnt | filesystem | the container sees its own `/` |
| uts | hostname | each container can have its own hostname |
| ipc | shared memory between processes | communication stays inside the container |
| user | user IDs | root inside can be non-root outside (not default in Docker, from memory, unchecked) |

The `net` row answers interview question 5: why the container's `localhost` is not the VM's database.

### 2.4 cgroups (control groups)

What: a Linux kernel feature that measures and limits resource use of a group of processes (CPU, RAM, I/O, number of processes).
Why: a buggy container must not use all the RAM of the server.
How: for example a 512 MB limit. If the group goes over it, the kernel kills the process (OOM = out of memory).
Without it: one container can bring the whole server down.

I saw cgroups on my own VM: `systemctl status docker` showed `CGroup: /system.slice/docker.service`, `Tasks: 9`, `Memory: 31.6M`. The kernel puts the Docker processes in one group and measures them.

### 2.5 Image, registry, Docker Hub

| Term | Meaning |
|---|---|
| image | A ready-made package: a program plus the files and libraries it needs. Like a zip file (a simplification). It does not run by itself. |
| container | An image that is running (a process). More in block 2. |
| registry | A server that stores images. |
| Docker Hub | The public registry. Like GitHub, but for images. |
| pull | Download an image from a registry. |
| digest | `sha256:...` hash of an exact image, like a hash in Git. |
| Docker client / daemon | `docker` (the command I type) sends messages to `dockerd` (the background program that does the work). |

`hello-world` is a tiny program written by the Docker team. It only prints a message and exits. Its only purpose is to test the installation.

---

## 3. Comparison table (rewrite)

The rows "Isolation" and "RAM" are from the mentor. The others come from my own voice explanation. I must rewrite all of it in my own words.

| Feature | VM | Container |
|---|---|---|
| Kernel | Has its own kernel | No kernel. A process on the host kernel |
| OS inside | Full OS, like a real computer with virtual CPU and RAM | No full OS. Only the app and what it needs (libraries) from the image |
| Start speed | Slow (boots an OS) | Very fast (starts one process) |
| Size | Heavy (my VM: 25 GB disk) | Light (`hello-world` is tiny; not measured yet) |
| When the program ends | VM stays on | Container ends too (`Exited (0)`) |
| Isolation | Strong: separate kernel | Weaker: shared kernel, separation by namespaces and cgroups |
| RAM | Fixed amount reserved for the whole OS (4 GB) | Only what the process uses |

---

## 4. Steps and commands

All commands ran on the VM. Every command has its reason.

### Step 0: Snapshot
VirtualBox snapshot `before-docker`. Why: a recovery point before changing the system.

### Step 1: Check for old Docker packages
```bash
dpkg --get-selections | grep -E 'docker|containerd|runc'
```
- `dpkg --get-selections` lists installed packages. `|` passes it to `grep`. `grep -E` keeps lines that match one of the words.
- Why: unofficial Docker packages conflict with the official one.
- Result: no output = nothing installed (silence is good).

### Step 2: Prepare tools
```bash
sudo apt update && sudo apt install -y ca-certificates curl
```
- `apt update` refreshes the package list. `&&` runs the next command only if the first worked. `-y` answers yes.
- `ca-certificates` lets HTTPS be verified. `curl` downloads files.
- Result: both were already installed.
- `sudo` asked for the password of my user `nilu` on the VM.

### Step 3: Download Docker's signing key
```bash
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
```
- `install -d` creates a directory (mode 0755). `curl -fsSL` downloads quietly, fails on errors, follows redirects. `-o` saves to a file.
- Why: apt uses the key to check that packages really come from Docker and were not changed. Without it apt refuses the repository.
- Result: no output.

### Step 4: Make the key readable
```bash
sudo chmod a+r /etc/apt/keyrings/docker.asc
ls -l /etc/apt/keyrings/docker.asc
```
- `chmod a+r`: everybody can read. Why: apt runs as another system user and must read the key.
- Result: `-rw-r--r-- 1 root root 3817 ... docker.asc`

### Step 5: Add the Docker repository
```bash
sudo tee /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
```
- `tee` writes input to a file and shows it. `<<EOF ... EOF` (heredoc) is the input. `$(...)` runs a command and inserts its output.
- Why: apt only installs from addresses listed in sources files.
- Result: `Suites: resolute`, `Architectures: amd64`.

### Step 6: Refresh the package list
```bash
sudo apt update
```
- Why: apt must learn about the new repository.
- Result: lines with `download.docker.com ... resolute` appeared, no errors.

### Step 7: Install Docker Engine
```bash
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

| Package | Job |
|---|---|
| `docker-ce` | the Docker Engine (the daemon `dockerd`) |
| `docker-ce-cli` | the `docker` command |
| `containerd.io` | lower-level program that really runs containers |
| `docker-buildx-plugin` | builds images (block 3) |
| `docker-compose-plugin` | `docker compose` (week 7) |

- At the end the tool `needrestart` printed a message about a new kernel and deferred service restarts. This is about old Ubuntu updates, not about Docker. No reboot needed now.

### Step 8: Check the daemon
```bash
sudo systemctl status docker
```
- Result: `enabled` (starts at boot) and `Active: active (running)`, main process `dockerd`.

### Step 9: First container
```bash
sudo docker run hello-world
```
- `docker` is the client, `run` creates and starts a container, `hello-world` is the image name.
- Always `sudo docker` (the `docker` group is root-equivalent).
- What happened: image not on the VM (`Unable to find image 'hello-world:latest' locally`), so the daemon pulled it from Docker Hub, created a container, the program printed `Hello from Docker!` and exited.
- The 4 steps in the output: client contacted daemon, daemon pulled the image from Docker Hub, daemon created a container, daemon streamed the output to my terminal.

### Step 10: List containers
```bash
sudo docker ps -a
```
- `ps` lists containers. `-a` includes stopped ones (without `-a` only running ones).
- Real result:
```text
CONTAINER ID   IMAGE         COMMAND    CREATED         STATUS                     NAMES
6191486f33de   hello-world   "/hello"   7 minutes ago   Exited (0) 7 minutes ago   youthful_brattain
```
- `COMMAND "/hello"`: the only thing this container ran. It printed and ended, so the container ended. `Exited (0)` means it ended without error.

---

## 5. What I learned (key points)

1. A VM has its own kernel and OS. A container is a process on the host kernel.
2. Container = process + namespaces + cgroups + filesystem from an image.
3. When the main process ends, the container ends. A VM stays on.
4. An image is a ready-made package (program + libraries). Someone else can build it and share it on a registry like Docker Hub.
5. `docker` (client) talks to `dockerd` (daemon). They are two programs.
6. The `net` namespace is why `localhost` inside a container is not the VM's `localhost`.

## 6. Questions

1. What does a container isolate, and what does it not isolate? (hint: it shares the kernel)
2. What is an image, and where did `hello-world` come from?
3. Why did the `hello-world` container end?
4. Why is a container lighter than a VM?