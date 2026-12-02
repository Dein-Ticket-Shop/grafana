#!/usr/bin/env bash
set -e

# `make build-docker-full` always tags its output grafana/grafana-oss:dev (see
# TAG_SUFFIX/build-docker-full in the Makefile) - it does not read VERSION.
SRC_IMG_NAME="grafana-oss:dev"
VERSION="$(node -p "require('./package.json').version")"
# IMAGE_REVISION=<n> tags a rebuild of the same Grafana release as <version>-<n> (fork-only
# fixes, base image refreshes). Never reuse a tag that is or was deployed.
DEST_IMG_NAME="grafana-oss:$VERSION${IMAGE_REVISION:+-$IMAGE_REVISION}"

echo "🕓 Building Docker image..."
make build-docker-full

# Since 13.3 most core datasources (postgres, loki, prometheus, ...) run as separate
# processes from data/plugins-bundled. Upstream fills that directory only in its tarball
# build; build-docker-full builds from source and ships it empty (.dockerignore excludes
# data*). It also still ships the in-tree frontends of those datasources under
# public/app/plugins/datasource, which load first and shadow the catalog copies, then fail
# with "fork/exec .../gpx_*: no such file". So, to match upstream's release image:
# - download the catalog builds the same way the tarball build does and copy them in
#   (the plugins dir is its own build context, so the repo's .dockerignore does not apply)
# - drop every in-tree datasource with a backend that Grafana no longer runs in-process,
#   i.e. whose ID is not registered in coreplugins.go.
echo "🕓 Downloading bundled catalog plugins (linux/amd64)..."
make data/plugins-bundled OS=linux ARCH=amd64
IN_PROCESS_IDS="$(grep -oE '^\s+[A-Za-z]+ += "[a-z-]+"' pkg/services/pluginsintegration/coreplugin/coreplugins.go | grep -oE '"[a-z-]+"' | tr -d '"' | tr '\n' ' ')"
echo "In-process datasources: $IN_PROCESS_IDS"
docker buildx build --platform linux/amd64 --load -t grafana/$SRC_IMG_NAME \
  --build-arg IN_PROCESS_IDS="$IN_PROCESS_IDS" -f - data/plugins-bundled <<'EOF'
FROM grafana/grafana-oss:dev
ARG IN_PROCESS_IDS
USER root
RUN cd /usr/share/grafana/public/app/plugins/datasource && for d in *; do \
      f="$d/dist/plugin.json"; [ -f "$f" ] || f="$d/plugin.json"; \
      grep -q '"executable"' "$f" || continue; \
      id="$(sed -n 's/^ *"id": *"\([^"]*\)".*/\1/p' "$f" | head -n 1)"; \
      case " $IN_PROCESS_IDS " in *" $id "*) ;; *) echo "removing in-tree $d ($id)"; rm -rf "$d" ;; esac; \
    done
COPY --chown=472:0 --chmod=777 . /usr/share/grafana/data/plugins-bundled/
USER 472
EOF

# Tag accordingly to upload to rg.fr-par.scw.cloud/dein-ticket-shop
echo "🕓 Tagging Docker image as $DEST_IMG_NAME..."
docker tag grafana/$SRC_IMG_NAME rg.fr-par.scw.cloud/dein-ticket-shop/$DEST_IMG_NAME

# Push to the registry
echo "🕓 Pushing Docker image to registry..."
docker push rg.fr-par.scw.cloud/dein-ticket-shop/$DEST_IMG_NAME

echo "✅ Docker image successfully built and pushed to rg.fr-par.scw.cloud/dein-ticket-shop/$DEST_IMG_NAME"
