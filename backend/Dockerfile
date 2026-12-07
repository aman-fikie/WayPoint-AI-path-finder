
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
    swi-prolog-nox \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY . .

ENV PORT=10000

EXPOSE 10000

CMD ["swipl", "-q", "-s", "server.pl", "-g", "start_server", "-t", "halt"]
