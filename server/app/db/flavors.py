"""One legacy flavor value becomes one shared tag, including compound names."""

from sqlalchemy import select
from sqlalchemy.dialects.sqlite import insert

from app.db.schema_002 import dish_tags, dishes, tags
from app.modules.identity.security import key, now


def flavor_tag(db, name, stamp):
    normalized = key(name)
    db.execute(
        insert(tags)
        .values(
            name=name.strip(), name_key=normalized, created_at=stamp, updated_at=stamp
        )
        .on_conflict_do_nothing(index_elements=[tags.c.name_key])
    )
    return db.scalar(select(tags.c.id).where(tags.c.name_key == normalized))


def convert_flavors(db):
    # Data-only conversion also covers local previews already on schema 005.
    rows = db.execute(
        select(dishes.c.id, dishes.c.flavor).where(dishes.c.flavor.is_not(None))
    ).all()
    stamp = now()
    for dish_id, flavor in rows:
        if key(flavor):
            tag_id = flavor_tag(db, flavor, stamp)
            db.execute(
                insert(dish_tags)
                .values(dish_id=dish_id, tag_id=tag_id, created_at=stamp)
                .on_conflict_do_nothing()
            )
        db.execute(
            dishes.update()
            .where(dishes.c.id == dish_id)
            .values(flavor=None, rev=dishes.c.rev + 1, updated_at=stamp)
        )
