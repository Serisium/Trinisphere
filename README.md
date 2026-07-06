# Trinisphere

Trinisphere is a virtual machine or bare-metal OS which provides container-based isolation and management tools to a tree-based fleet of agent workers.

> Please note: this repository currently holds documentation and research notes prior to any implementations. Details are subject to change, and present code is not guaranteed to match the docs.

Settled design decisions live in [ARCHITECTURE.md](ARCHITECTURE.md).
## Installation
Trinisphere requires a virtual machine or bare metal installation to run. Suited for either local sandboxed work or remote work on a powerful server, the experience is seamless.
### Podman Desktop
The easiest way to run Trinisphere is locally, using tooling built into [Podman Desktop](https://podman-desktop.io/). Podman Desktop ships with several useful tools for managing and monitoring a set of containers.

Once installed, [create a new Podman machine](https://podman-desktop.io/docs/podman/creating-a-podman-machine) with the default image, then switch its OS to Trinisphere:

```sh
podman machine os apply <trinisphere-image> --restart
```

The switch is atomic and reversible — `podman machine ssh sudo bootc rollback` returns the machine to its previous OS.
### Bare Metal
Trinisphere also provides an atomic, bootc-based image which provides the same functionality as the Podman Desktop VM image, but is suited for installation on a physical machine and remote control.

> TODO: Implement and describe installation process via https://docs.fedoraproject.org/en-US/bootc/bare-metal/

Once installed and accessible over network, you may [add your machine to Podman Desktop](https://podman-desktop.io/docs/podman/podman-remote) by running `podman system connection add trinisphere ssh://core@<IP>`
## Usage
Trinisphere simplifies both context management and permission structures by making them inherent to your task graph. Each task gets its own container, inherits the context of the nodes above it, and is ready to immediately begin work on the task assigned to it.

Once Trinisphere has started, it already has several containers already running:

- **equip** - equip is Trinisphere's control plane. It has access to the podman socket, can create new workers, and provides tool access and a permissions model to each worker.
- **dolt** - dolt is a git-like, MySQL compatible database. It stores your task tree, distributes memory to agents, and is the storage layer backing beads.
### Permissions
By default, each worker runs inside a rootless container and can only interact with the verbs given to it by `equip` and its own installed tools. These permissions can be extended in a few ways, via manual intervention in `equip`.

- **Horizontal control** - A worker with horizontal control enabled is permitted to message, manage, and start workers on the same node hierarchy as it. Place one at t0 to act as your quick assistant, routing tasks into other t0 projects. Or designate a t1 task under a certain project tree as your research and ticketwriter and give it horizontal control to spin off workers which report back to the project root.
- **Network access** - Workers are never given network access; they interact with the world only through the verbs given to them by `equip`. When a task needs to reach something new, expand `equip` with more verbs and MCP servers rather than opening the network.
- **Persistence** - Containers marked as persistent will be installed as a Quadlet service into the Trinisphere system. These containers will automatically startup with the system, will never be pruned, and are suitable for long-running tasks.
### Agents
Trinisphere provides a framework for sandboxing and managing containerized workers, but is completely agnostic towards the actual running workload. Deterministic containers, long-running tasks, and short-lived agents all have the same capabilities.

No agent runtimes are written yet; a runtime container for the `pi` coding agent will be the first. Each runtime starts up with its own instructions for interacting in this environment.
## License
MIT

