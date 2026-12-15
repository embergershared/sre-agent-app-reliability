import json

import pytest

from orders_api.config import DEFAULT_PORT, DEFAULT_WORKERS, load_settings

FULL_SHA = "f392d7c0123456789abcdef0123456789abcdef0"


@pytest.fixture
def no_build_file(tmp_path):
    return tmp_path / "missing.json"


@pytest.fixture
def build_file(tmp_path):
    path = tmp_path / "build_info.json"
    path.write_text(
        json.dumps({"commit_sha": FULL_SHA, "pr_number": 12, "pr_title": "Catalog: new headlamp"}),
        encoding="utf-8",
    )
    return path


def test_defaults_when_nothing_is_set(no_build_file):
    settings = load_settings({}, no_build_file)
    assert settings.commit_short == "local"
    assert settings.port == DEFAULT_PORT
    assert settings.workers == DEFAULT_WORKERS
    assert settings.log_level == "INFO"


def test_commit_is_shown_as_the_short_hash(no_build_file):
    settings = load_settings({"APP_COMMIT_SHA": FULL_SHA}, no_build_file)
    assert settings.commit_short == "f392d7c"


def test_build_settings_are_read(no_build_file):
    settings = load_settings(
        {
            "APP_PR_NUMBER": "12",
            "APP_PR_TITLE": "Prices: round per line",
            "PORT": "8080",
            "WEB_CONCURRENCY": "4",
            "LOG_LEVEL": "debug",
        },
        no_build_file,
    )
    assert (settings.pr_number, settings.pr_title) == ("12", "Prices: round per line")
    assert (settings.port, settings.workers, settings.log_level) == (8080, 4, "DEBUG")


def test_a_port_that_is_not_a_number_fails_loudly(no_build_file):
    with pytest.raises(ValueError, match="PORT"):
        load_settings({"PORT": "eighty"}, no_build_file)


def test_the_build_file_gives_the_version(build_file):
    settings = load_settings({}, build_file)
    assert settings.commit_short == "f392d7c"
    assert (settings.pr_number, settings.pr_title) == ("12", "Catalog: new headlamp")


def test_environment_wins_over_the_build_file(build_file):
    settings = load_settings({"APP_PR_NUMBER": "99"}, build_file)
    assert settings.pr_number == "99"
    assert settings.commit_short == "f392d7c"


def test_a_build_file_that_is_not_an_object_fails_loudly(tmp_path):
    path = tmp_path / "build_info.json"
    path.write_text("[1, 2]", encoding="utf-8")
    with pytest.raises(ValueError, match="JSON object"):
        load_settings({}, path)


def test_the_telemetry_connection_string_is_read(no_build_file):
    settings = load_settings({"APPLICATIONINSIGHTS_CONNECTION_STRING": " test "}, no_build_file)
    assert settings.telemetry_connection_string == "test"
