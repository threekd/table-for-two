"""Linux container entry point. Initialization secrets are issued separately."""

import os
from contextlib import contextmanager
from pathlib import Path


@contextmanager
def exclusive(root: Path):
    import fcntl

    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    try:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit("Data volume busy. Stop the application first.") from None
        yield
    finally:
        os.close(fd)


if __name__ == "__main__":
    import uvicorn

    from app.core.settings import Settings
    from app.db.database import database, migrate

    os.umask(0o077)
    path = Settings().db_path
    with exclusive(path.parent):
        engine = database(path)
        migrate(engine)
        engine.dispose()
        uvicorn.run(
            "app.main:app",
            host="0.0.0.0",
            port=8000,
            access_log=False,
            proxy_headers=False,
        )
