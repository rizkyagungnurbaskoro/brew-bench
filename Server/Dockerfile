# ---- build ----
FROM swift:6.0-jammy AS build
RUN apt-get update && apt-get install -y --no-install-recommends libsqlite3-dev && rm -rf /var/lib/apt/lists/*
WORKDIR /build
COPY Shared ./Shared
COPY Server ./Server
WORKDIR /build/Server
# The committed Package.resolved is authoritative: a drifted Package.swift fails the build instead of re-resolving.
RUN swift build -c release --static-swift-stdlib --force-resolved-versions
RUN mkdir /staging && cp "$(swift build -c release --force-resolved-versions --show-bin-path)/App" /staging/ && cp -R Resources /staging/Resources

# ---- run ----
FROM ubuntu:jammy
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates tzdata libsqlite3-0 && rm -rf /var/lib/apt/lists/* \
    && useradd --user-group --create-home --home-dir /app vapor
WORKDIR /app
COPY --from=build --chown=vapor:vapor /staging /app
USER vapor:vapor
ENV LOG_LEVEL=info
EXPOSE 8080
ENTRYPOINT ["./App"]
CMD ["serve", "--env", "production", "--hostname", "0.0.0.0", "--port", "8080"]
