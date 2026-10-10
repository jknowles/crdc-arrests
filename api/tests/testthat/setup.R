for (f in list.files(file.path("..","..","R"), pattern="\\.R$", full.names=TRUE)) source(f)
# fixture DB path available to all tests
TEST_API_DB <- fixture_api_db()
# Both vintages, laid out as the container fetches them, plus their open contexts.
TEST_DATA_DIR <- fixture_data_dir()
TEST_RELEASES <- load_releases(c("2025.1", "2026.1"), data_dir = TEST_DATA_DIR)
REL_2025 <- TEST_RELEASES$releases[["2025.1"]]
REL_2026 <- TEST_RELEASES$releases[["2026.1"]]
withr::defer(close_releases(TEST_RELEASES), teardown_env())
