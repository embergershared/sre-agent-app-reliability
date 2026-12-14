import pytest

from orders_api.config import DEFAULT_PORT, DEFAULT_WORKERS, load_settings


def test_defaults_when_nothing_is_set():
    settings = load_settings({})
    assert settings.commit_short == "local"
    assert settings.port == DEFAULT_PORT
    assert settings.workers == DEFAULT_WORKERS
    assert settings.log_level == "INFO"


def test_commit_is_shown_as_the_short_hash():
    settings = load_settings({"APP_COMMIT_SHA": "f392d7c0123456789abcdef0123456789abcdef0"})
    assert settings.commit_short == "f392d7c"


def test_build_settings_are_read():
    settings = load_settings(
        {
            "APP_PR_NUMBER": "12",
            "APP_PR_TITLE": "Prices: round per line",
            "PORT": "8080",
            "WEB_CONCURRENCY": "4",
            "LOG_LEVEL": "debug",
        }
    )
    assert (settings.pr_number, settings.pr_title) == ("12", "Prices: round per line")
    assert (settings.port, settings.workers, settings.log_level) == (8080, 4, "DEBUG")


def test_a_port_that_is_not_a_number_fails_loudly():
    with pytest.raises(ValueError, match="PORT"):
        load_settings({"PORT": "eighty"})
