from pydantic import BaseModel


class Media(BaseModel):
    id: str
    mime_type: str
    byte_size: int
    width: int
    height: int


def info(row):
    return Media(
        id=str(row.id),
        mime_type=row.mime_type,
        byte_size=row.byte_size,
        width=row.width,
        height=row.height,
    )
