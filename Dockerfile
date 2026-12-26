# ForeverCore (TrinityCore "forever" branch, WoW Forever client) - https://github.com/Karrz1/ForeverCore
#
# Stage 1: compile worldserver + bnetserver (+ extractors)
# Stage 2: download the Forever database release (world + hotfixes)
# Stage 3: slim runtime image
#
# Built by GitHub Actions (docker-deploy-workflows), which passes the exact
# ForeverCore commit as TC_REVISION. Locally you can use a branch or tag too.

ARG UBUNTU_VERSION=24.04

############################ build ############################
FROM ubuntu:${UBUNTU_VERSION} AS build

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates git cmake make gcc g++ clang \
        libmysqlclient-dev libssl-dev libbz2-dev libreadline-dev libncurses-dev libboost-all-dev \
    && rm -rf /var/lib/apt/lists/*

ARG TC_REPO=https://github.com/Karrz1/TrinityCore.git
# A full commit hash (CI), or a branch / tag name (local builds)
ARG TC_REVISION=forever
RUN git init -q /src/TrinityCore \
    && git -C /src/TrinityCore remote add origin "${TC_REPO}" \
    && git -C /src/TrinityCore fetch --depth 1 origin "${TC_REVISION}" \
    && git -C /src/TrinityCore checkout -q FETCH_HEAD

# Fixes not merged upstream yet (docker/patches/*.patch, applied in name order).
# A patch ForeverCore already contains is skipped; one that conflicts fails the build.
COPY docker/patches/ /patches/
RUN for p in /patches/*.patch; do [ -e "$p" ] || continue; \
      if git -C /src/TrinityCore apply --check "$p" 2>/dev/null; then \
        echo "applying $p"; git -C /src/TrinityCore apply "$p"; \
      elif git -C /src/TrinityCore apply --reverse --check "$p" 2>/dev/null; then \
        echo "SKIP (already in source): $p"; \
      else echo "FAILED (conflicts with source): $p"; exit 1; fi; \
    done

# PLAYERBOTS=1: compile the optional player bots (needs TC_REVISION from the forever-bots branch)
ARG PLAYERBOTS=0
# BUILD_JOBS: lower it on small machines (GCC needs ~2 GB RAM per job on the biggest files)
ARG BUILD_JOBS=4
# TOOLS=1: also build mapextractor / vmap4extractor / vmap4assembler / mmaps_generator
ARG TOOLS=1

# CascLib opens every CASC file O_RDWR on Linux, which fails (EROFS) on the read-only client mount used by the
# extractor service. Fall back to O_RDONLY: the extractors only read. Skipped if the source already has the fix.
RUN F=/src/TrinityCore/dep/CascLib/src/common/FileStream.cpp; \
    if ! grep -q "errno == EROFS" "$F"; then \
      sed -i 's|handle = open(szFileName, oflag \| O_LARGEFILE);|handle = open(szFileName, oflag \| O_LARGEFILE);\n        if(handle == -1 \&\& oflag == O_RDWR \&\& (errno == EROFS \|\| errno == EACCES))\n            handle = open(szFileName, O_RDONLY \| O_LARGEFILE);|' "$F"; \
    fi \
    && grep -q "errno == EROFS" "$F"

WORKDIR /src/TrinityCore/build
RUN if [ "${PLAYERBOTS}" = 1 ] && [ ! -f ../src/modules/PlayerbotV2/CMakeLists.txt ]; then \
        echo "PLAYERBOTS=1, but this source has no bot module: set TC_REVISION=forever-bots"; exit 1; \
    fi
RUN cmake .. \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/opt/trinitycore \
        -DTOOLS=${TOOLS} \
        -DBUILD_PLAYERBOT_V2=${PLAYERBOTS} \
        -DWITH_WARNINGS=0 \
    && make -j"${BUILD_JOBS}" \
    && make install \
    # keep a clean copy of the bot settings: the entrypoint restores it on every start
    && if [ "${PLAYERBOTS}" = 1 ]; then \
         test -f /opt/trinitycore/etc/worldserver.conf.d/playerbot.conf.dist \
         && cp -a /opt/trinitycore/etc/worldserver.conf.d /opt/trinitycore/etc/worldserver.conf.d.image; \
       fi

############################ database release ############################
FROM ubuntu:${UBUNTU_VERSION} AS tdb

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl p7zip-full \
    && rm -rf /var/lib/apt/lists/*

# The base database. Newer sql/updates and sql/custom files from the source commit are applied on top at first start.
# To use a newer Forever database release, change this URL (then run the workflow with "force-rebuild").
ARG TDB_URL=https://github.com/advocaite/TrinityCore/releases/download/forever-tdb-2026-10-14/TDB_full_forever_2026_10_14.7z
WORKDIR /tdb
RUN curl -fL --retry 3 -o tdb.7z "${TDB_URL}" \
    && 7z e -y tdb.7z '*.sql' -r \
    && rm tdb.7z \
    # the dump creates its views with DEFINER=`trinity`@`localhost`: as any other account (e.g. trinity@'%' in the
    # mysql container) that needs SUPER/SET_USER_ID and the import stops (error 1227). Without the clause the views
    # belong to the importing user.
    && sed -i -E 's#/\*!50013 DEFINER=`[^`]*`@`[^`]*` SQL SECURITY DEFINER \*/##' /tdb/*.sql \
    && ! grep -l 'DEFINER=' /tdb/*.sql \
    && ls -la /tdb

############################ runtime ############################
FROM ubuntu:${UBUNTU_VERSION}

ARG DEBIAN_FRONTEND=noninteractive
# mysql-client is required: the TrinityCore DB updater shells out to the `mysql` binary.
# openssl: the compose "setup" service creates the certificates with the openssl command line.
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates tzdata mysql-client openssl \
        libmysqlclient21 libssl3t64 libbz2-1.0 libreadline8t64 libncurses6 \
        libboost-filesystem1.83.0 libboost-program-options1.83.0 libboost-regex1.83.0 \
        libboost-locale1.83.0 libboost-thread1.83.0 libboost-iostreams1.83.0 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /opt/trinitycore /opt/trinitycore
# The updater looks for sql/ under the source directory baked in at build time
COPY --from=build /src/TrinityCore/sql /src/TrinityCore/sql
# worldserver's auto-setup imports TDB_full_*.sql from its working directory
COPY --from=tdb /tdb/ /opt/trinitycore/bin/
COPY docker/entrypoint.sh docker/extract.sh docker/bots-db.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/extract.sh /usr/local/bin/bots-db.sh \
    && mkdir -p /opt/trinitycore/data /opt/trinitycore/logs /opt/trinitycore/certs /opt/trinitycore/overrides

ENV LD_LIBRARY_PATH=/opt/trinitycore/lib
WORKDIR /opt/trinitycore/bin
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["worldserver"]
