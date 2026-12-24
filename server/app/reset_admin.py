"""Local administrator recovery. Passwords never enter argv or logs."""

from getpass import getpass

from sqlalchemy import select

from app.core.settings import Settings
from app.db.database import database, transaction
from app.db.schema_001 import users
from app.modules.identity.management import replace_password
from app.modules.identity.security import hasher


def recover(engine):
    with transaction(engine) as db:
        admin = db.execute(select(users).where(users.c.is_admin == 1)).one_or_none()
    if not admin:
        raise SystemExit("尚未初始化管理员")
    password = getpass(f"管理员 {admin.username} 的新密码（12～128 字符）: ")
    if not 12 <= len(password) <= 128 or password != getpass("再次输入新密码: "):
        raise SystemExit("密码长度不符或两次输入不一致，未修改")
    hashed = hasher.hash(password)
    with transaction(engine, write=True) as db:
        if not db.scalar(
            select(users.c.id).where(
                users.c.id == admin.id,
                users.c.is_admin == 1,
                users.c.password_hash == admin.password_hash,
            )
        ):
            raise SystemExit("账号已变更，请重试")
        replace_password(db, admin.id, hashed)
    print("管理员密码已更新，请在所有设备重新登录。")


if __name__ == "__main__":
    path = Settings().db_path
    if not path.is_file():
        raise SystemExit("未找到数据库，请检查实例配置")
    recover(database(path))
