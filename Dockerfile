FROM ruby:3.4-slim

WORKDIR /app

RUN apt-get update \
  && apt-get install -y --no-install-recommends build-essential pkg-config libsqlite3-dev \
  && rm -rf /var/lib/apt/lists/*

COPY . .
RUN bundle install \
  && chmod +x bin/zpl_catcher

ENV ZPL_CATCHER_DATA_DIR=/app/data
EXPOSE 9100/tcp 19100/tcp

CMD ["bundle", "exec", "zpl_catcher", "--http-host", "0.0.0.0"]
