from pathlib import Path
from typing import Literal
from urllib.parse import urlsplit

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="TFT_")
    environment: Literal["development", "test", "production"] = "production"
    db_path: Path = Path(__file__).resolve().parents[3] / ".local" / "family.sqlite3"
    web_dir: Path | None = None
    server_url: str = "https://localhost:5173"

    @model_validator(mode="after")
    def validate_origin(self):
        self.server_url = self.server_url.rstrip("/")
        url = urlsplit(self.server_url)
        local = (
            self.environment != "production"
            and url.hostname in ("localhost", "127.0.0.1")
            and url.scheme == "http"
        )
        if (
            not url.hostname
            or url.username is not None
            or url.path
            or url.fragment
            or url.query
            or (url.scheme != "https" and not local)
        ):
            raise ValueError("TFT_SERVER_URL must be an HTTPS origin")
        return self
