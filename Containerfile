# Trinisphere OS — derived podman machine image (see ARCHITECTURE.md).
# Tag must track the podman version inside the VM (ARCHITECTURE.md D1).
FROM quay.io/podman/machine-os:5.8

# Quadlets under users/ are instantiated for every linger-enabled user;
# on machine-os that is exactly `core` (ARCHITECTURE.md D5).
COPY os/trinisphere-hello.container /etc/containers/systemd/users/

RUN echo "trinisphere dev $(date -u +%Y-%m-%dT%H:%M:%SZ)" > /usr/lib/trinisphere-release

RUN bootc container lint
