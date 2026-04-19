#!/bin/bash -e
#
# Run a local container build of opensta-bin.
#
# Usage:
#   ./scripts/run_docker.sh [opensta_version] [image]
#
# Examples:
#   ./scripts/run_docker.sh                             # build 3.1.0 in manylinux_2_34_x86_64
#   ./scripts/run_docker.sh 3.1.0
#   ./scripts/run_docker.sh 3.1.0 manylinux_2_34_x86_64

opensta_version=${1:-3.1.0}
image=${2:-manylinux_2_34_x86_64}

echo "Building OpenSTA ${opensta_version} in ${image}..."

docker run --rm \
    --volume "$(pwd):/io" \
    --env opensta_version="${opensta_version}" \
    --env image="${image}" \
    --workdir /io \
    quay.io/pypa/${image} \
    /io/scripts/build.sh

echo "Done. Artifact in release/"
