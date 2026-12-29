from datetime import date
from typing import Annotated, Literal

from pydantic import (
    AfterValidator,
    BaseModel,
    BeforeValidator,
    Field,
    StringConstraints,
    model_validator,
)

from app.modules.catalog.taxonomy import Id
from app.modules.identity.models import Input
from app.modules.media.models import Media


def clean(value):
    return (value.strip() or None) if isinstance(value, str) else value


def calendar_day(value):
    date.fromisoformat(value)
    return value


Day = Annotated[
    str,
    StringConstraints(pattern=r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"),
    AfterValidator(calendar_day),
]
Kind = Literal["breakfast", "lunch", "dinner", "late_night", "other"]
Status = Literal["active", "completed"]
Name = Annotated[Annotated[str, Field(max_length=100)] | None, BeforeValidator(clean)]
Note = Annotated[Annotated[str, Field(max_length=2000)] | None, BeforeValidator(clean)]


class MealSummary(BaseModel):
    id: str
    rev: int
    meal_date: Day
    kind: Kind
    name: str | None
    note: str | None
    status: Status
    created_at: str
    updated_at: str
    completed_at: str | None
    recipe_count: int
    recipe_names: list[str]
    item_count: int
    skipped_count: int
    dish_names: list[str]


class MealPage(BaseModel):
    items: list[MealSummary]
    next_cursor: str | None
    household_today: Day


class MealItem(BaseModel):
    id: str
    dish_id: str
    name: str
    note: str | None
    is_skipped: bool
    is_actual: bool
    is_listed: bool
    is_simple: bool
    has_steps: bool
    cover: Media | None
    cutout: Media | None


class Meal(MealSummary):
    items: list[MealItem]
    photos: list[Media]


class Overview(BaseModel):
    revision: str
    current: MealPage | None = None
    earlier: MealPage | None = None
    details: dict[str, Meal] | None = None


class ItemAdd(Input):
    dish_id: Id
    note: Note = None


class ItemEdit(Input):
    item_id: Id
    note: Note = None
    is_skipped: bool = Field(default_factory=lambda: None)

    @model_validator(mode="after")
    def check_fields(self):
        if not self.model_fields_set - {"item_id"}:
            raise ValueError("Missing item change")
        return self


class MealCreate(Input):
    kind: Kind
    meal_date: Day = Field(default_factory=lambda: None)
    name: Name = None
    note: Note = None
    items: list[ItemAdd] = Field(default_factory=list)


class Abandon(Input):
    rev: int = Field(ge=1)


class MealChange(Abandon):
    meal_date: Day = Field(default_factory=lambda: None)
    kind: Kind = Field(default_factory=lambda: None)
    name: Name = None
    note: Note = None
    add: list[ItemAdd] = Field(default_factory=list)
    edit: list[ItemEdit] = Field(default_factory=list)


class ActualItem(Input):
    dish_id: Id
    note: Note = None


class MealPhotos(Abandon):
    photo_ids: list[Id]


class Completion(MealPhotos):
    actual_items: list[ActualItem]


class Correction(Abandon):
    actual_items: list[ActualItem]
    meal_date: Day = Field(default_factory=lambda: None)
    kind: Kind = Field(default_factory=lambda: None)
    name: Name = None
    note: Note = None


class CorrectionCommit(Correction):
    impact_token: str
    confirmed: bool


class WishRef(BaseModel):
    id: str
    rev: int
    name: str
    archived: bool


class AffectedItem(BaseModel):
    item_id: str
    name: str
    records: int = 0
    wish_count: int
    wishes: list[WishRef]


class Impact(BaseModel):
    rev: int
    impact_token: str
    expires_at: str
    requires_confirmation: bool
    affected: list[AffectedItem]
    restorable: list[MealItem]
