FROM rocker/r-ver:4.6.0

RUN apt-get update && apt-get install -y --no-install-recommends \
    libcurl4-openssl-dev libssl-dev libz-dev curl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

RUN install2.r --error --skipinstalled \
    plumber DBI duckdb jsonlite

WORKDIR /app
COPY R/ /app/R/
COPY plumber.R /app/plumber.R
COPY llms.txt /app/llms.txt
COPY release_notes.json /app/release_notes.json
COPY entrypoint.sh fetch-releases.sh /app/
RUN chmod +x /app/entrypoint.sh /app/fetch-releases.sh

# Data is fetched at first run from each release's immutable Hugging Face tag,
# never committed. A release is served only once it is listed in RELEASES, so
# the default serves 2025.1 alone; add 2026.1 when its tag is published.
ENV RELEASES=2025.1
ENV DATA_URL_TEMPLATE=https://huggingface.co/datasets/civilytics/crdc-school-arrest-rates/resolve/civilytics-crdc-arrests-{release}/summary.duckdb
ENV API_DATA_DIR=/app/data

EXPOSE 8000
ENTRYPOINT ["/app/entrypoint.sh"]
