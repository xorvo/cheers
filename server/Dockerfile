FROM rust:1-bookworm AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY server/Cargo.toml server/
COPY linux/Cargo.toml linux/
COPY Tests/shared/Cargo.toml Tests/shared/
COPY Shared/web_link.rs Shared/
COPY server/src/ server/src/
RUN cargo build --locked --release -p cheers-server

FROM debian:bookworm-slim
COPY --from=build /src/target/release/cheers-server /usr/local/bin/
USER 1000:1000
WORKDIR /data
EXPOSE 8743
ENTRYPOINT ["cheers-server", "--db", "/data/cheers.sqlite3"]
CMD ["serve", "--host", "0.0.0.0", "--cert", "/data/server.crt", "--key", "/data/server.key"]
