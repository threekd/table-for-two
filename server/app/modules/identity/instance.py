import os

from fastapi import APIRouter, Request
from pydantic import BaseModel
from sqlalchemy import select

from app.db.database import transaction
from app.db.schema_001 import household

router = APIRouter()


class Limits(BaseModel):
    markdown_bytes: int
    image_bytes: int
    image_pixels: int
    image_types: list[str]


class Instance(BaseModel):
    initialized: bool
    instance_key: str | None
    api_majors: list[int]
    features: list[str]
    limits: Limits


@router.get("/instance")
def discover(request: Request) -> Instance:
    with transaction(request.app.state.engine) as db:
        key = db.scalar(select(household.c.instance_key))
    return Instance(
        initialized=key is not None,
        instance_key=key,
        api_majors=[1],
        features=[
            *(["menu_snapshot", "menu_order"] if menu_enabled() else []),
            "favorites",
            "menu_filters",
            "meal_table",
            "meal_overview",
            "journal",
            "item_ratings",
            "wishes",
        ],
        limits=Limits(
            markdown_bytes=1024**2,
            image_bytes=15 * 1024**2,
            image_pixels=40_000_000,
            image_types=["image/jpeg", "image/png", "image/webp"],
        ),
    )


def menu_enabled():
    return os.environ.get("TFT_MENU_ENABLED", "1") != "0"
