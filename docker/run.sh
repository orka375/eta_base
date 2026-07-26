#!/bin/bash

set +e

function show_help() {
  echo -e "
Usage:
  run.sh [OPTIONS]

Options:
  -i, --image_name        Name of the image (default: ros2_<ros_distro>_eta_base)
  -c, --container_name    Name of the container (default: ros2_<ros_distro>_eta_base_container)
  -d, --ros_distro        ROS 2 distro: kilted or jazzy (default: kilted)
      --use_nvidia        Enable NVIDIA runtime
  -h, --help              Show this help

Examples:
  ./run.sh
  ./run.sh --ros_distro jazzy
  ./run.sh --use_nvidia
"
}

echo "Running the container..."

# -----------------------
# Paths
# -----------------------

REPOSITORY_FOLDER_PATH="$(cd "$(dirname "$0")"; cd ..; pwd)"
REPOSITORY_FOLDER_NAME="$(basename "$REPOSITORY_FOLDER_PATH")"

ROS_DISTRO=""
IMAGE_NAME=""
CONTAINER_NAME=""
NVIDIA_FLAGS=""

SSH_PATH="/home/$USER/.ssh"
SSH_AUTH_SOCK_USER="$SSH_AUTH_SOCK"

WORKSPACE_SRC_CONTAINER="/home/$(whoami)/ws/src/$REPOSITORY_FOLDER_NAME"
WORKSPACE_ROOT_CONTAINER="/home/$(whoami)/ws"

# -----------------------
# Arguments
# -----------------------

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--image_name)
            IMAGE_NAME="$2"
            shift 2
            ;;
        -c|--container_name)
            CONTAINER_NAME="$2"
            shift 2
            ;;
        -d|--ros_distro)
            ROS_DISTRO="$2"
            shift 2
            ;;
        --use_nvidia)
            NVIDIA_FLAGS="--gpus=all -e NVIDIA_DRIVER_CAPABILITIES=all"
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo "Unknown argument: $1"
            exit 1
            ;;
    esac
done


# -----------------------
# Defaults
# -----------------------

ROS_DISTRO=${ROS_DISTRO:-kilted}
IMAGE_NAME=${IMAGE_NAME:-ros2_${ROS_DISTRO}_eta_base}
CONTAINER_NAME=${CONTAINER_NAME:-ros2_${ROS_DISTRO}_eta_base_container}


# -----------------------
# X11 setup
# -----------------------

echo "Configuring X11..."

if [ -z "$DISPLAY" ]; then
    export DISPLAY=:0
    echo "DISPLAY was empty. Setting DISPLAY=$DISPLAY"
fi

if [ ! -d /tmp/.X11-unix ]; then
    echo "Warning: /tmp/.X11-unix does not exist on the host. X11 apps will not work until the host X socket is available."
fi

if command -v xhost >/dev/null 2>&1; then
    xhost +local:
else
    echo "Warning: xhost not found"
fi


# -----------------------
# Build cache folders
# -----------------------

mkdir -p "${REPOSITORY_FOLDER_PATH}/.build"
mkdir -p "${REPOSITORY_FOLDER_PATH}/.install"

sudo chown -R "$USER" "${REPOSITORY_FOLDER_PATH}/.build"
sudo chown -R "$USER" "${REPOSITORY_FOLDER_PATH}/.install"


# -----------------------
# Check container exists
# -----------------------

if sudo docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo "
Error:
Container '$CONTAINER_NAME' already exists.

Remove it with:
  docker rm $CONTAINER_NAME

or choose another name.
"
    exit 1
fi


# -----------------------
# Docker run
# -----------------------

echo "Starting container:"
echo "  Image:     $IMAGE_NAME"
echo "  Container: $CONTAINER_NAME"
echo "  ROS:       $ROS_DISTRO"
echo "  DISPLAY:   $DISPLAY"


sudo docker run \
    --privileged \
    --net=host \
    --ipc=host \
    --pid=host \
    -it \
    $NVIDIA_FLAGS \
    \
    -e DISPLAY="$DISPLAY" \
    -e QT_X11_NO_MITSHM=1 \
    -e SSH_AUTH_SOCK="$SSH_AUTH_SOCK_USER" \
    \
    -v /tmp/.X11-unix:/tmp/.X11-unix:rw \
    -v "$(dirname "$SSH_AUTH_SOCK_USER")":"$(dirname "$SSH_AUTH_SOCK_USER")" \
    \
    -v "${REPOSITORY_FOLDER_PATH}:${WORKSPACE_SRC_CONTAINER}" \
    -v "${REPOSITORY_FOLDER_PATH}/.build:${WORKSPACE_ROOT_CONTAINER}/build:rw" \
    -v "${REPOSITORY_FOLDER_PATH}/.install:${WORKSPACE_ROOT_CONTAINER}/install:rw" \
    -v "$SSH_PATH:$SSH_PATH" \
    \
    --name "$CONTAINER_NAME" \
    "$IMAGE_NAME"


# -----------------------
# Cleanup
# -----------------------

function onexit() {

    echo ""
    read -p "Save container changes into image '$IMAGE_NAME'? [y/n]: " answer

    if [[ "${answer:0:1}" =~ y|Y ]]; then
        echo "Saving image..."
        sudo docker commit "$CONTAINER_NAME" "$IMAGE_NAME"
    fi

    sudo docker stop "$CONTAINER_NAME" >/dev/null 2>&1
    sudo docker rm "$CONTAINER_NAME" >/dev/null 2>&1

    if command -v xhost >/dev/null 2>&1; then
        xhost -local:
    fi
}

trap onexit EXIT