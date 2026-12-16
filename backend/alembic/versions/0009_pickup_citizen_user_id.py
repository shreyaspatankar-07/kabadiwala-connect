"""Link pickup_requests to the authenticated citizen account that booked them.

Revision ID: 0009_pickup_citizen_user_id
Revises: 0008_pickup_notes
Create Date: 2026-12-16 10:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import context, op

# revision identifiers, used by Alembic.
revision: str = "0009_pickup_citizen_user_id"
down_revision: str | None = "0008_pickup_notes"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

TABLE = "pickup_requests"
COLUMN = "citizen_user_id"
INDEX = "idx_pickup_requests_citizen_user_id"


def upgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    existing_cols = (
        {c["name"] for c in inspector.get_columns(TABLE)} if inspector is not None else set()
    )

    if COLUMN not in existing_cols:
        # users.id is a native UUID primary key (see 0003_pickup_requests), so the
        # foreign key column must use the exact same type.
        op.add_column(
            TABLE,
            sa.Column(COLUMN, sa.UUID(), nullable=True),
        )
        op.create_foreign_key(
            "fk_pickup_requests_citizen_user_id",
            TABLE,
            "users",
            [COLUMN],
            ["id"],
            ondelete="SET NULL",
        )

    existing_indexes = (
        {i["name"] for i in inspector.get_indexes(TABLE)} if inspector is not None else set()
    )
    if INDEX not in existing_indexes:
        op.create_index(INDEX, TABLE, [COLUMN], unique=False, if_not_exists=True)


def downgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    existing_indexes = (
        {i["name"] for i in inspector.get_indexes(TABLE)} if inspector is not None else set()
    )
    if INDEX in existing_indexes:
        op.drop_index(INDEX, table_name=TABLE)

    existing_fks = (
        {fk["name"] for fk in inspector.get_foreign_keys(TABLE)} if inspector is not None else set()
    )
    if "fk_pickup_requests_citizen_user_id" in existing_fks:
        op.drop_constraint("fk_pickup_requests_citizen_user_id", TABLE, type_="foreignkey")

    existing_cols = (
        {c["name"] for c in inspector.get_columns(TABLE)} if inspector is not None else set()
    )
    if COLUMN in existing_cols:
        op.drop_column(TABLE, COLUMN)
