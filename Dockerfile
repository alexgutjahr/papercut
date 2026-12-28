# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

# The last stage is the server: one static binary and the CA certificates, nothing else.
# `./dev` uses the `toolbox` stage, which adds every linter to the compiler.

FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS debian

# Downloads are pinned by checksum. CONTRIBUTING.md says how to update them.
FROM scratch AS blood-amd64
ADD --checksum=sha256:0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84 https://github.com/anomalyco/blood/releases/download/v0.0.25/blood-0.0.25-linux-x86_64.tar.gz /blood.tar.gz
FROM scratch AS blood-arm64
ADD --checksum=sha256:68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249 https://github.com/anomalyco/blood/releases/download/v0.0.25/blood-0.0.25-linux-arm64.tar.gz /blood.tar.gz
# hadolint ignore=DL3006
FROM blood-${TARGETARCH} AS blood

FROM debian AS toolchain
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates clang curl git jq libc6-dev lld musl-dev unzip \
    && rm -rf /var/lib/apt/lists/*
COPY --from=blood /blood.tar.gz /tmp/
RUN mkdir /opt/blood && tar -xzf /tmp/blood.tar.gz -C /opt/blood
ENV PATH=/opt/blood:$PATH

FROM toolchain AS build
WORKDIR /src
# The dependencies get their own layer, so that only a change to them downloads them again.
COPY workspace.blood package.lock ./
COPY core/package.blood core/
COPY server/package.blood server/
RUN blood pkg fetch
COPY core core
COPY server server
# By default Blood targets recent CPUs. Paperless often runs on small home servers that are not.
ENV BLOOD_CPU=generic
RUN blood --frozen build papercut_server.main --release --target "$(uname -m)-unknown-linux-musl" -o /papercut

FROM koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149 AS shellcheck
FROM mvdan/shfmt:v3.15.0@sha256:4c931dbe323812524e4ca7bd8d845eca0733067ad89123d518d2a4aa5c886a25 AS shfmt
FROM hadolint/hadolint:v2.18.0@sha256:e4093683fae651e75680fc691340cc9c1b800f207c9f7a87e60d25658bd8ae57 AS hadolint
FROM rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667 AS actionlint
FROM ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516 AS zizmor
FROM ghcr.io/gitleaks/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f AS gitleaks
FROM lycheeverse/lychee:0.25.0@sha256:8ee9f98d9812310c5b20b14b8f805df0360acce988ea3cb50fcb3a6a8505643f AS lychee
FROM mstruebing/editorconfig-checker:4.1.0@sha256:497e2ac9684b4e4655b354931d2564b41444be894ec3b657e3df6e4d1fb69fe5 AS editorconfig-checker

# These two publish no images.
FROM scratch AS downloads-amd64
ADD --checksum=sha256:ad35291c4ebbb00541464f74ad47691e265e8d096f17d6a47ad32f853a75ab2b https://github.com/dprint/dprint/releases/download/0.67.2/dprint-x86_64-unknown-linux-gnu.zip /dprint.zip
ADD --checksum=sha256:e9f7ad767336661a22b4977e929bdb8fef3d3d1ddb630e0cace651058e762681 https://github.com/crate-ci/typos/releases/download/v1.53.0/typos-v1.53.0-x86_64-unknown-linux-musl.tar.gz /typos.tar.gz
FROM scratch AS downloads-arm64
ADD --checksum=sha256:8044ecff93d4e2f1f4c1bc54eef59d2b2a6dbf04d2f7a1c363b7bc13726eaee6 https://github.com/dprint/dprint/releases/download/0.67.2/dprint-aarch64-unknown-linux-gnu.zip /dprint.zip
ADD --checksum=sha256:836dc050ba38f728ec8ed35ecb6d47d2959a8a6a9f22003c2dac0e08e605f7e6 https://github.com/crate-ci/typos/releases/download/v1.53.0/typos-v1.53.0-aarch64-unknown-linux-musl.tar.gz /typos.tar.gz
# hadolint ignore=DL3006
FROM downloads-${TARGETARCH} AS downloads

FROM toolchain AS toolbox
COPY --from=shellcheck /bin/shellcheck /usr/local/bin/
COPY --from=shfmt /bin/shfmt /usr/local/bin/
COPY --from=hadolint /bin/hadolint /usr/local/bin/
COPY --from=actionlint /usr/local/bin/actionlint /usr/local/bin/
COPY --from=zizmor /usr/bin/zizmor /usr/local/bin/
COPY --from=gitleaks /usr/bin/gitleaks /usr/local/bin/
COPY --from=lychee /usr/local/bin/lychee /usr/local/bin/
COPY --from=editorconfig-checker /usr/bin/editorconfig-checker /usr/local/bin/
COPY --from=downloads /dprint.zip /typos.tar.gz /tmp/
RUN unzip -q /tmp/dprint.zip -d /usr/local/bin && tar -xzf /tmp/typos.tar.gz -C /usr/local/bin ./typos
# Anyone may write here, because `./dev` runs as the user who called it.
RUN mkdir -m 1777 /cache
ENV HOME=/cache IN_TOOLBOX=1
# The repository belongs to the caller, whose user does not exist in here.
RUN git config --system --add safe.directory /repo
WORKDIR /repo

FROM scratch
COPY --from=toolchain /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /papercut /papercut
USER 65532:65532
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --start-interval=1s CMD ["/papercut", "healthcheck"]
ENTRYPOINT ["/papercut"]
