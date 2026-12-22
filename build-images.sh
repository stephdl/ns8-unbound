#!/bin/bash

#
# Copyright (C) 2023 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Terminate on error
set -e

# Prepare variables for later use
images=()
# The image will be pushed to GitHub container registry
repobase="${REPOBASE:-ghcr.io/stephdl}"
# Configure the image name
reponame="unbound"
# Node.js 25+ no longer ships Corepack, install it from npm
# renovate: datasource=npm packageName=corepack
corepack_version=0.37.0
# Base image of the Unbound recursive resolver
# renovate: datasource=docker packageName=docker.io/library/alpine
alpine_version=3.25.1
# Bump the alpine_3_25 repository by hand when alpine_version moves to a new branch
# renovate: datasource=repology packageName=alpine_3_25/unbound
unbound_version=1.26.3

# Create a new empty container image
container=$(buildah from scratch)

# Reuse existing nodebuilder-unbound container, to speed up builds
if ! buildah containers --format "{{.ContainerName}}" | grep -q nodebuilder-unbound; then
    echo "Pulling NodeJS runtime..."
    buildah from --name nodebuilder-unbound -v "${PWD}:/usr/src:Z" docker.io/library/node:26.15.0-slim
    buildah run nodebuilder-unbound sh -c "npm install -g corepack@${corepack_version} && corepack enable"
fi

# Write the Unbound version in metadata.json for the About page, put the file back on exit
metadata_backup=$(mktemp)
cp ui/public/metadata.json "${metadata_backup}"
trap 'cp "${metadata_backup}" ui/public/metadata.json; rm -f "${metadata_backup}"' EXIT
metadata_tmp=$(mktemp)
jq --arg u "${unbound_version}" \
    '.upstream_name = "Unbound \($u)"' \
    ui/public/metadata.json > "${metadata_tmp}"
mv "${metadata_tmp}" ui/public/metadata.json

echo "Build static UI files with node..."
buildah run \
    --workingdir=/usr/src/ui \
    --env="NODE_OPTIONS=--openssl-legacy-provider" \
    nodebuilder-unbound \
    sh -c "yarn install && yarn build"

# Add imageroot directory to the container image
buildah add "${container}" imageroot /imageroot
buildah add "${container}" ui/dist /ui
# Setup the entrypoint, allow one instance per node, ask to reserve one TCP port and set a rootless container
buildah config --entrypoint=/ \
    --label="org.nethserver.max-per-node=1" \
    --label="org.nethserver.tcp-ports-demand=1" \
    --label="org.nethserver.rootfull=0" \
    --label="org.nethserver.authorizations=node:fwadm cluster:reader traefik@any:reader traefik@node:fulladm samba@any:reader" \
    --label="org.nethserver.min-core=3.16.0" \
    --label="org.nethserver.images=${repobase}/unbound-server:${IMAGETAG:-latest}" \
    "${container}"
# Commit the image
buildah commit "${container}" "${repobase}/${reponame}"

# Append the image URL to the images array
images+=("${repobase}/${reponame}")

# Unbound recursive resolver, published by the unbound pod on LISTEN_IP:53
echo "Building the unbound-server image..."
container=$(buildah from "docker.io/library/alpine:${alpine_version}")
# The ~ pin accepts any Alpine -rN revision, old revisions are dropped from the mirrors
buildah run "${container}" sh -c "apk add --no-cache unbound~${unbound_version} drill"
buildah add "${container}" unbound/unbound.conf /etc/unbound/unbound.conf
buildah add --chmod 0755 "${container}" unbound/entrypoint.sh /usr/local/bin/entrypoint.sh
buildah add --chmod 0755 "${container}" unbound/install-tls /usr/local/bin/install-tls
# unbound-checkconf in a one-shot container refuses an include directory that does not exist
buildah run "${container}" sh -c "mkdir -p /run/unbound-dot && : > /run/unbound-dot/dot.conf"
buildah config --entrypoint='["/usr/local/bin/entrypoint.sh"]' --cmd='[]' "${container}"
buildah commit "${container}" "${repobase}/unbound-server"
images+=("${repobase}/unbound-server")

#
# Setup CI when pushing to Github. 
# Warning! docker::// protocol expects lowercase letters (,,)
if [[ -n "${CI}" ]]; then
    # Set output value for Github Actions
    printf "images=%s\n" "${images[*],,}" >> "${GITHUB_OUTPUT}"
else
    # Just print info for manual push
    printf "Publish the images with:\n\n"
    for image in "${images[@],,}"; do printf "  buildah push %s docker://%s:%s\n" "${image}" "${image}" "${IMAGETAG:-latest}" ; done
    printf "\n"
fi
