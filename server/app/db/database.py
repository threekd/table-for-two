from contextlib import contextmanager
from pathlib import Path

from alembic import command
from alembic.config import Config
from sqlalchemy import URL, create_engine, event
from sqlalchemy.orm import Session

from app.db.flavors import convert_flavors


def database(path: Path):
    engine = create_engine(
        URL.create("sqlite", database=str(path)), connect_args={"timeout": 5}
    )

    @event.listens_for(engine, "connect")
    def configure(conn, record):
        conn.execute("PRAGMA foreign_keys=ON")

    return engine


@contextmanager
def transaction(engine, write=False):
    with Session(engine) as session, session.begin():
        session.connection().exec_driver_sql("BEGIN IMMEDIATE" if write else "BEGIN")
        yield session


def migrate(engine, revision="head"):
    config = Config()
    config.set_main_option(
        "script_location", str(Path(__file__).resolve().parents[2] / "migrations")
    )
    with engine.begin() as connection:
        connection.exec_driver_sql("BEGIN IMMEDIATE")
        config.attributes["connection"] = connection
        command.upgrade(config, revision)
        if revision == "head":
            convert_flavors(connection)
